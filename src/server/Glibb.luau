-- Verwandelt Spieler (und Bewohner-NPCs) in Glibbs: weiche, blaue Gelee-Tropfen.
--
-- Unter dem Gelee steckt die normale R15-Figur von Roblox. Sie bleibt für Physik, Kollision und
-- die Standard-Animationen zuständig, wird aber komplett unsichtbar (auch Arme, Beine, Gesicht,
-- Hüte und Kleidung). Darüber kommt die eigentliche Figur aus Ellipsoiden (Part + SpecialMesh
-- "Sphere"), die per Weld an den R15-Teilen hängen:
--   * drei sich überlappende Hüll-Ellipsoide (Bauch, Brust, Kopf) = ein Tropfen ohne Hals,
--   * darin dunklere, deckende Kerne (Tiefe) und Luftblasen,
--   * Gesicht auf der Kopf-Hülle (Augen, Pupillen, Brauen, Mund, Bäckchen, Glanzflecke),
--   * kurze Ärmchen mit Fäustlingen (an UpperArm/LowerArm/Hand) und Stummelfüße (an den Füßen).
-- Alle Maße stehen in der Tabelle MASSE und sind relativ zur tatsächlichen Größe der R15-Figur.
--
-- Material-Wahl: Die Hülle ist SmoothPlastic mit etwas Transparenz und Reflectance, NICHT Glass.
-- Glass zeigt in Roblox andere durchsichtige Teile dahinter nicht an (Luftblasen, Glanz, Bäckchen
-- würden verschwinden). Die Kerne sind ganz deckend (Transparency 0): so landen sie im normalen
-- Render-Durchgang und es gibt keine Sortier-Flackerei zwischen Hülle und Kern.
--
-- Das Wackeln selbst passiert auf dem Client (src/client/Wackeln.luau), anhand dieser Markierungen:
--   Tag "GlibbWeld" an jedem Weld   (Attribute BasisC0: CFrame, Gewicht: number)
--   Tag "GlibbMesh" an jedem Mesh   (Attribut BasisScale: Vector3)
--   Tag "GlibbAuge" an den Augäpfel-Meshes, "GlibbMund" am Mund-Mesh, "GlibbBraue" an den Brauen
--   (Attribut Seite: -1 links, 1 rechts, an Augen und Brauen)
-- Am Charakter-Model: Attribute "Glibb" (true) und "GlibbFarbe" (Color3).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Kleidung = require(ReplicatedStorage.Shared.Kleidung)

local Glibb = {}

-- Abschnitt: Maßtabelle -------------------------------------------------------------------------

-- Einheit H = Höhe der R15-Figur vom Boden bis zur Kopf-Oberkante (Spieler etwa 4,8 Studs).
-- Alle Längen unten sind Vielfache von H, damit die Figur bei jeder Avatar-Größe gleich aussieht.
-- Körper-Positionen (mitte) sind Vector3.new(rechts, Höhe über dem Boden, nach vorne).
-- Größen (groesse) sind Vector3.new(Breite, Höhe, Tiefe) des Ellipsoids (volle Durchmesser).
-- Gesichtsteile liegen auf einer Oberfläche: u = waagerecht (-1 .. 1, Anteil der halben Breite,
-- + = rechte Seite der Figur), v = senkrecht (-1 .. 1, Anteil der halben Höhe). Die Lage auf der
-- Oberfläche rechnet der Code mit der Ellipsoid-Gleichung aus. raus = wie weit die Mitte des
-- Teils vor (+) bzw. unter (-) der Oberfläche liegt (in H, entlang der Flächennormale).
-- gewicht = wie stark das Teil auf dem Client nachschwingt (0 = gar nicht, 1 = normal).
local MASSE = {
	-- Gelee-Hülle (äußere Schicht) und Kern (innen, dunkler)
	Huelle = { material = Enum.Material.SmoothPlastic, transparenz = 0.15, reflexion = 0.1 },
	Kern = { material = Enum.Material.SmoothPlastic, transparenz = 0, dunkler = 0.3, satter = 0.08 },

	Farben = {
		Augapfel = Config.Farben.Auge,
		Pupille = Config.Farben.Pupille,
		Augenglanz = Color3.fromRGB(255, 255, 255),
		Braue = Color3.fromRGB(38, 34, 66),
		Mund = Color3.fromRGB(70, 28, 56),
		Baeckchen = Color3.fromRGB(255, 132, 168),
		-- für rosa/rote Glibbs, damit die Bäckchen auf ähnlichem Ton sichtbar bleiben
		BaeckchenKraeftig = Color3.fromRGB(236, 78, 124),
		Glanz = Color3.fromRGB(255, 255, 255),
		Blase = Config.Farben.Blase,
	},

	-- Die drei Hüll-Ellipsoide, die zusammen den Tropfen bilden (unten breit, oben schmaler).
	-- haft = R15-Teil, dem das Ellipsoid folgt.
	Koerper = {
		{
			name = "Bauch",
			haft = "LowerTorso",
			mitte = Vector3.new(0, 0.42, 0),
			groesse = Vector3.new(0.78, 0.74, 0.62),
			gewicht = 0.5,
		},
		{
			name = "Brust",
			haft = "UpperTorso",
			mitte = Vector3.new(0, 0.575, 0.01),
			groesse = Vector3.new(0.67, 0.67, 0.61),
			gewicht = 1.0,
		},
		{
			name = "Kopf",
			haft = "Head",
			mitte = Vector3.new(0, 0.68, 0.02),
			groesse = Vector3.new(0.61, 0.62, 0.65),
			gewicht = 1.5,
		},
	},

	-- Dunklere Kerne in den Hüllen. mitte relativ zur Mitte der Träger-Hülle (rechts, hoch, vorne).
	-- Bauch- und Brust-Kern sitzen etwas hinten, damit das Kurier-Paket im Bauch sichtbar bleibt.
	Kerne = {
		{ traeger = "Bauch", mitte = Vector3.new(0, -0.02, -0.07), groesse = Vector3.new(0.6, 0.54, 0.42) },
		{ traeger = "Brust", mitte = Vector3.new(0, 0.0, -0.06), groesse = Vector3.new(0.5, 0.48, 0.42) },
		{ traeger = "Kopf", mitte = Vector3.new(0, 0.02, -0.02), groesse = Vector3.new(0.46, 0.46, 0.48) },
	},

	-- Luftblasen knapp unter der Oberfläche einer Hülle (raus negativ = im Gelee)
	Blasen = {
		{ traeger = "Bauch", u = 0.45, v = -0.15, raus = -0.04, groesse = 0.075, transparenz = 0.35, gewicht = 0.4 },
		{ traeger = "Bauch", u = -0.55, v = -0.35, raus = -0.035, groesse = 0.055, transparenz = 0.35, gewicht = 0.4 },
	},

	-- Glanzflecke auf der Kopf-Hülle: ein großer weicher und ein kleiner harter.
	-- drehung = Neigung in Grad (um die Flächennormale)
	Glanz = {
		{
			u = -0.4,
			v = 0.8,
			groesse = Vector3.new(0.17, 0.11, 0.03),
			raus = -0.006,
			drehung = 35,
			transparenz = 0.55,
		},
		{
			u = -0.62,
			v = 0.5,
			groesse = Vector3.new(0.045, 0.045, 0.02),
			raus = -0.004,
			drehung = 0,
			transparenz = 0.05,
		},
	},

	-- Gesicht auf der Kopf-Hülle. u wird für die linke Seite gespiegelt (außer beim Augenglanz).
	Gesicht = {
		-- Augäpfel: weiß, leicht oval, ragen etwas aus der Oberfläche
		Auge = { u = 0.34, v = 0.32, groesse = Vector3.new(0.165, 0.195, 0.11), raus = -0.012, gewicht = 0.25 },
		-- Pupille auf dem Augapfel (u, v relativ zum Augapfel; u > 0 = zur Nase hin)
		Pupille = { u = 0.1, v = -0.06, groesse = Vector3.new(0.105, 0.13, 0.05), raus = -0.008 },
		-- Glanzpunkt auf der Pupille (u, v relativ zur Pupille, nicht gespiegelt: Licht von einer Seite)
		Augenglanz = { u = -0.4, v = 0.42, groesse = Vector3.new(0.034, 0.034, 0.02), raus = -0.004 },
		-- Brauen: kleine dunkle Bögen über den Augen. drehung in Grad, + = äußeres Ende höher.
		-- neigung < 0 kippt die Unterkante in den Kopf, so dass nur ein Bogen herausschaut.
		Braue = {
			u = 0.33,
			v = 0.74,
			groesse = Vector3.new(0.125, 0.06, 0.03),
			raus = -0.008,
			drehung = -6,
			neigung = -45,
		},
		-- Mund: dunkles Oval, oben in den Kopf gekippt (neigung in Grad), so dass nur die untere
		-- Hälfte herausschaut: ein offenes Lächeln. Der Client macht daraus beim Erschrecken ein "O".
		Mund = { u = 0, v = -0.1, groesse = Vector3.new(0.13, 0.085, 0.03), raus = -0.012, neigung = 40 },
		-- Bäckchen: rosa, flach, halb durchsichtig
		Baeckchen = { u = 0.6, v = -0.07, groesse = Vector3.new(0.12, 0.07, 0.025), raus = -0.004, transparenz = 0.3 },
	},

	-- Ärmchen: gehen von der Schulter schräg nach unten-außen. schulterHoehe in H über dem Boden,
	-- einzug = wie weit die Schulter in der Hülle steckt, winkel = Abspreizen in Grad von senkrecht.
	-- Oberes Stück hängt an UpperArm, unteres an LowerArm, der Fäustling an der Hand.
	Arm = {
		schulterHoehe = 0.64,
		einzug = 0.04,
		laenge = 0.3,
		winkel = 28,
		dicke = 0.13,
		tiefe = 0.12,
		ueberlappung = 0.05,
		gewichtOben = 0.7,
		gewichtUnten = 0.9,
	},
	Faeustling = { groesse = Vector3.new(0.16, 0.15, 0.15), ueberstand = 0.03, gewicht = 1.0 },

	-- Stummelfüße: flache Ellipsoide an den R15-Füßen, schauen vorne unter dem Bauch hervor.
	-- aussen/vorne = Versatz gegenüber dem R15-Fuß, hebung = Abstand der Unterseite zum Boden.
	Fuss = { groesse = Vector3.new(0.21, 0.12, 0.28), aussen = 0.03, vorne = 0.07, hebung = 0, gewicht = 0.25 },

	-- Tropfen-Locke oben auf der Kopf-Hülle (Erkennungszeichen): ein schmales Ellipsoid und eine kleine
	-- Kugel. mitte = Versatz zur Mitte der Kopf-Hülle (rechts, hoch, vorne) in H, kippung in Grad.
	Locke = {
		{
			mitte = Vector3.new(0, 0.32, -0.02),
			groesse = Vector3.new(0.14, 0.2, 0.14),
			kippung = Vector3.new(12, 0, 10),
		},
		{ mitte = Vector3.new(0.035, 0.41, -0.045), groesse = Vector3.new(0.08, 0.08, 0.08), kippung = Vector3.zero },
	},
	LockeGewicht = 1.6, -- wackelt kräftig nach

	-- Gesichter aus dem Kleiderschrank: Augen flacher (augeHoehe = Anteil der normalen Höhe), Brauen
	-- tiefer bzw. schräger (braueV, braueDrehung je Seite: links, rechts)
	Gesichter = {
		cool = { augeHoehe = 0.62, braueV = 0.62, braueDrehung = { 4, 4 } },
		frech = { augeHoehe = 1, braueV = 0.74, braueDrehung = { -6, 22 }, braueHoch = { 0, 0.08 } },
	},

	-- Falls die R15-Figur seltsame Maße liefert
	ErsatzHoehe = 4.8,
}

-- Abschnitt: Hilfsfunktionen (Mathe) ------------------------------------------------------------

-- Punkt auf der Vorderseite (-Z) eines Ellipsoids mit den Halbachsen ha (in Studs).
-- Ellipsoid-Gleichung: (x/a)² + (y/b)² + (z/c)² = 1  =>  z = -c · sqrt(1 - u² - v²)
-- mit x = u·a, y = v·b. Die Flächennormale ist (x/a², y/b², z/c²).
-- Rückgabe: CFrame im Raum des Ellipsoids, um raus (Studs) entlang der Normale verschoben,
-- LookVector = Normale nach außen. drehungGrad dreht das Teil um die Normale, neigungGrad kippt
-- die Oberkante des Teils in die Fläche hinein (Drehung um die lokale X-Achse).
local function aufOberflaeche(
	ha: Vector3,
	u: number,
	v: number,
	raus: number,
	drehungGrad: number?,
	neigungGrad: number?
): CFrame
	local summe = u * u + v * v
	if summe > 0.99 then
		-- Punkt läge neben dem Ellipsoid: auf den Rand zurückziehen
		local f = math.sqrt(0.99 / summe)
		u *= f
		v *= f
		summe = 0.99
	end
	local x = u * ha.X
	local y = v * ha.Y
	local z = -ha.Z * math.sqrt(1 - summe)
	local normale = Vector3.new(x / (ha.X * ha.X), y / (ha.Y * ha.Y), z / (ha.Z * ha.Z)).Unit
	local p = Vector3.new(x, y, z) + normale * raus
	local cf = CFrame.lookAt(p, p + normale)
	if drehungGrad and drehungGrad ~= 0 then
		cf *= CFrame.Angles(0, 0, math.rad(drehungGrad))
	end
	if neigungGrad and neigungGrad ~= 0 then
		cf *= CFrame.Angles(math.rad(neigungGrad), 0, 0)
	end
	return cf
end

-- Halbe Breite des Tropfens (in H) auf der Höhe y (in H über dem Boden), Schnitt durch die Mitte
local function halbBreite(y: number): number
	local breite = 0
	for _, k in MASSE.Koerper do
		local dy = (y - k.mitte.Y) / (k.groesse.Y / 2)
		if math.abs(dy) < 1 then
			breite = math.max(breite, k.groesse.X / 2 * math.sqrt(1 - dy * dy))
		end
	end
	return breite
end

-- Dunklere, etwas sattere Farbe für den Kern
local function kernFarbe(farbe: Color3): Color3
	local h, s, v = farbe:ToHSV()
	return Color3.fromHSV(h, math.min(1, s + MASSE.Kern.satter), v * (1 - MASSE.Kern.dunkler))
end

-- Bäckchen-Farbe: auf rosa/roten Körpern ein kräftigeres Rosa, sonst sind sie kaum zu sehen
local function baeckchenFarbe(farbe: Color3): Color3
	local h = farbe:ToHSV()
	local hb = MASSE.Farben.Baeckchen:ToHSV()
	local abstand = math.abs(h - hb)
	abstand = math.min(abstand, 1 - abstand)
	if abstand < 0.1 then
		return MASSE.Farben.BaeckchenKraeftig
	end
	return MASSE.Farben.Baeckchen
end

-- Abschnitt: Gelee-Teile bauen ------------------------------------------------------------------

type Stil = {
	farbe: Color3,
	material: Enum.Material?,
	transparenz: number?,
	reflexion: number?,
	schatten: boolean?,
}

-- Ein Ellipsoid: Part (1x1x1) mit Kugel-Mesh. groesse = Durchmesser in Studs.
local function neuesTeil(name: string, groesse: Vector3, stil: Stil, cf: CFrame): (Part, SpecialMesh)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(1, 1, 1)
	p.Color = stil.farbe
	p.Material = stil.material or Enum.Material.SmoothPlastic
	p.Transparency = stil.transparenz or 0
	p.Reflectance = stil.reflexion or 0
	p.CastShadow = stil.schatten == true
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CFrame = cf
	p:SetAttribute("GlibbTeil", true)

	-- Die Form kommt vom Mesh, damit der Client sie quetschen kann (BasisScale = Ruhegröße)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = groesse
	mesh:SetAttribute("BasisScale", groesse)
	CollectionService:AddTag(mesh, "GlibbMesh")
	mesh.Parent = p
	return p, mesh
end

-- Hängt teil per Weld an haft. Die CFrame des Teils muss vorher schon stimmen.
local function schweisse(teil: BasePart, haft: BasePart, versatz: CFrame, gewicht: number)
	local weld = Instance.new("Weld")
	weld.Name = "GlibbWeld"
	weld.Part0 = haft
	weld.Part1 = teil
	weld.C0 = versatz
	weld.C1 = CFrame.new()
	weld:SetAttribute("BasisC0", versatz)
	weld:SetAttribute("Gewicht", gewicht)
	CollectionService:AddTag(weld, "GlibbWeld")
	weld.Parent = teil
end

-- Bau-Zustand einer Figur
type Huelle = { teil: BasePart, ha: Vector3 }
type Bau = {
	character: Model,
	ordner: Folder,
	wurzel: BasePart,
	H: number, -- Figurhöhe in Studs
	boden: number, -- Bodenhöhe im Raum des HumanoidRootPart (Ruhelage)
	lagen: { [BasePart]: CFrame }, -- Ruhelagen der R15-Teile relativ zum HumanoidRootPart
	farbe: Color3,
	huellen: { [string]: Huelle },
	fuesse: { [number]: BasePart }, -- Stummelfüße (-1 links, 1 rechts), für Schuhe
	anzahl: number,
}

-- Ruhelage eines R15-Teils relativ zum HumanoidRootPart
local function lage(bau: Bau, teil: BasePart): CFrame
	return bau.lagen[teil] or bau.wurzel.CFrame:ToObjectSpace(teil.CFrame)
end

-- Punkt aus der Maßtabelle (rechts, hoch, vorne in H) in den Raum des HumanoidRootPart
local function wurzelPunkt(bau: Bau, v: Vector3): Vector3
	return Vector3.new(v.X * bau.H, bau.boden + v.Y * bau.H, -v.Z * bau.H)
end

-- Gelee-Teil an einem R15-Teil. ziel = gewünschte Lage im Raum des HumanoidRootPart (Ruhe).
local function anR15(
	bau: Bau,
	name: string,
	haft: BasePart,
	ziel: CFrame,
	groesse: Vector3,
	stil: Stil,
	gewicht: number
): (Part, SpecialMesh)
	local versatz = lage(bau, haft):Inverse() * ziel
	local p, mesh = neuesTeil(name, groesse, stil, haft.CFrame * versatz)
	schweisse(p, haft, versatz, gewicht)
	p.Parent = bau.ordner
	bau.anzahl += 1
	return p, mesh
end

-- Gelee-Teil an einem anderen Gelee-Teil (Gesicht auf dem Kopf, Pupille auf dem Auge usw.)
local function anGelee(
	bau: Bau,
	name: string,
	traeger: BasePart,
	versatz: CFrame,
	groesse: Vector3,
	stil: Stil,
	gewicht: number
): (Part, SpecialMesh)
	local p, mesh = neuesTeil(name, groesse, stil, traeger.CFrame * versatz)
	schweisse(p, traeger, versatz, gewicht)
	p.Parent = bau.ordner
	bau.anzahl += 1
	return p, mesh
end

-- Abschnitt: R15-Figur lesen --------------------------------------------------------------------

local R15_NAMEN = {
	HumanoidRootPart = true,
	Head = true,
	UpperTorso = true,
	LowerTorso = true,
	LeftUpperArm = true,
	LeftLowerArm = true,
	LeftHand = true,
	RightUpperArm = true,
	RightLowerArm = true,
	RightHand = true,
	LeftUpperLeg = true,
	LeftLowerLeg = true,
	LeftFoot = true,
	RightUpperLeg = true,
	RightLowerLeg = true,
	RightFoot = true,
}

-- Ruhelagen aller Teile relativ zum HumanoidRootPart, aus den Motor6D-Gelenken gerechnet
-- (Part1 = Part0 · C0 · C1⁻¹). So stört eine gerade laufende Animation die Maße nicht.
local function ruheLagen(character: Model, wurzel: BasePart): { [BasePart]: CFrame }
	local lagen: { [BasePart]: CFrame } = { [wurzel] = CFrame.new() }
	local motoren: { Motor6D } = {}
	for _, d in character:GetDescendants() do
		if d:IsA("Motor6D") and d.Part0 and d.Part1 then
			table.insert(motoren, d)
		end
	end
	-- Gelenkkette von der Wurzel aus durchlaufen (höchstens so viele Runden wie Gelenke)
	for _ = 1, #motoren do
		local neu = false
		for _, m in motoren do
			local p0, p1 = m.Part0 :: BasePart, m.Part1 :: BasePart
			if lagen[p0] and not lagen[p1] then
				lagen[p1] = lagen[p0] * m.C0 * m.C1:Inverse()
				neu = true
			elseif lagen[p1] and not lagen[p0] then
				lagen[p0] = lagen[p1] * m.C1 * m.C0:Inverse()
				neu = true
			end
		end
		if not neu then
			break
		end
	end
	return lagen
end

-- R15-Teil nach Namen, sonst Ersatzteil (z. B. wenn ein Rig keine Hände hat)
local function holeTeil(character: Model, name: string, ersatz: BasePart): BasePart
	local t = character:FindFirstChild(name)
	if t and t:IsA("BasePart") then
		return t
	end
	return ersatz
end

-- Höhe der Figur (H) und Bodenhöhe im Raum des HumanoidRootPart, aus den echten Teilgrößen
local function figurMasse(bau: Bau, humanoid: Humanoid, kopf: BasePart): (number, number)
	local oberkante = lage(bau, kopf).Y + kopf.Size.Y / 2
	local boden: number? = nil
	for _, name in { "LeftFoot", "RightFoot" } do
		local fuss = bau.character:FindFirstChild(name)
		if fuss and fuss:IsA("BasePart") then
			local unterkante = lage(bau, fuss).Y - fuss.Size.Y / 2
			boden = if boden then math.min(boden, unterkante) else unterkante
		end
	end
	if not boden then
		boden = -(humanoid.HipHeight + bau.wurzel.Size.Y / 2)
	end
	local H = oberkante - (boden :: number)
	if not (H > 1.5 and H < 40) then
		-- NaN oder unsinnige Werte: lieber eine normale Figur bauen
		H = MASSE.ErsatzHoehe
		boden = oberkante - H
	end
	return H, boden :: number
end

-- Abschnitt: R15-Figur verstecken ---------------------------------------------------------------

-- Gehört das Teil zur R15-Figur (und nicht zum Gelee oder zum Kurier-Paket)?
local function istKoerperteil(character: Model, inst: Instance): boolean
	if not inst:IsA("BasePart") or inst.Parent ~= character then
		return false
	end
	if inst:GetAttribute("GlibbTeil") == true then
		return false
	end
	return R15_NAMEN[inst.Name] == true or inst:FindFirstChildOfClass("Motor6D") ~= nil
end

-- Hüte, Haare, Kleidung
local function istSchmuck(inst: Instance): boolean
	return inst:IsA("Accoutrement") or inst:IsA("Clothing") or inst:IsA("ShirtGraphic")
end

local function versteckeTeil(teil: BasePart)
	teil.Transparency = 1
	teil.CastShadow = false
	for _, kind in teil:GetChildren() do
		if kind:IsA("Decal") then -- Gesicht "face" (auch Texture ist ein Decal)
			kind:Destroy()
		end
	end
end

-- Eigener Roblox-Avatar: Hüte, Haare, Brillen und Halsschmuck des Spielers trägt der Glibb mit.
-- Roblox lädt sie über die HumanoidDescription an die (unsichtbare) R15-Figur; hier werden sie vor dem
-- Aufräumen als Vorlagen gemerkt und in baueAvatarSchmuck vergrößert an die Kopf-Hülle geschweißt.
-- AccessoryType -> Kleiderschrank-Kategorie (trägt der Spieler dort etwas, ersetzt das den Avatar-Schmuck)
local AVATAR_ARTEN: { [string]: string } = { Hat = "Kopf", Hair = "Kopf", Face = "Brille", Neck = "Hals" }
local avatarVorlagen: { [Model]: { Accessory } } = {}
local avatarGesehen: { [Model]: { [Instance]: boolean } } = {}

local function avatarArt(inst: Instance): string?
	if not inst:IsA("Accessory") then
		return nil
	end
	local ok, typ = pcall(function()
		return (inst :: Accessory).AccessoryType.Name
	end)
	return if ok then AVATAR_ARTEN[typ] else nil
end

-- Merkt erlaubten Avatar-Schmuck einer Spielerfigur als Vorlage. true, wenn etwas Neues dazukam.
local function merkeAvatarSchmuck(character: Model, inst: Instance): boolean
	if not Players:GetPlayerFromCharacter(character) or not avatarArt(inst) then
		return false
	end
	local gesehen = avatarGesehen[character] or {}
	avatarGesehen[character] = gesehen
	if gesehen[inst] then
		return false
	end
	gesehen[inst] = true
	inst.Archivable = true
	local ok, kopie = pcall(function()
		return inst:Clone()
	end)
	if not ok or not kopie then
		return false
	end
	local liste = avatarVorlagen[character] or {}
	avatarVorlagen[character] = liste
	if #liste >= 6 then
		kopie:Destroy()
		return false
	end
	table.insert(liste, kopie :: Accessory)
	return true
end

local function vergissAvatar(character: Model)
	local liste = avatarVorlagen[character]
	if liste then
		for _, v in liste do
			v:Destroy()
		end
	end
	avatarVorlagen[character] = nil
	avatarGesehen[character] = nil
end

-- Alles Sichtbare der R15-Figur entfernen bzw. unsichtbar machen. true, wenn neuer Avatar-Schmuck
-- gemerkt wurde (die Figur sollte dann neu eingekleidet werden).
local function aufraeumen(character: Model): boolean
	local neu = false
	for _, kind in character:GetChildren() do
		if istSchmuck(kind) then
			if merkeAvatarSchmuck(character, kind) then
				neu = true
			end
			kind:Destroy()
		elseif istKoerperteil(character, kind) then
			versteckeTeil(kind :: BasePart)
		end
	end
	return neu
end

-- Wird gesetzt, sobald neuEinkleiden definiert ist (nachgeladener Avatar-Schmuck)
local nachAvatarSchmuck: ((Model) -> ())? = nil

-- Später nachgeladene Hüte, Kleidung, Gesichter oder Körperteile ebenfalls verstecken
local verbindungen: { [Model]: { RBXScriptConnection } } = {}

local function trenne(character: Model)
	local liste = verbindungen[character]
	if liste then
		for _, c in liste do
			c:Disconnect()
		end
		verbindungen[character] = nil
	end
end

local function beobachteNachladen(character: Model)
	trenne(character)
	local liste = {}
	local warImSpiel = character:IsDescendantOf(game)

	table.insert(
		liste,
		character.DescendantAdded:Connect(function(inst)
			-- Erst im nächsten Moment ändern: direkt beim Einfügen darf man den Parent nicht ändern
			if inst.Parent == character and istSchmuck(inst) then
				task.defer(function()
					if inst.Parent then
						local neu = merkeAvatarSchmuck(character, inst)
						inst:Destroy()
						if neu and nachAvatarSchmuck then
							nachAvatarSchmuck(character)
						end
					end
				end)
			elseif istKoerperteil(character, inst) then
				task.defer(function()
					if inst.Parent == character then
						versteckeTeil(inst :: BasePart)
					end
				end)
			elseif inst:IsA("Decal") and inst.Parent and istKoerperteil(character, inst.Parent) then
				task.defer(function()
					if inst.Parent then
						inst:Destroy()
					end
				end)
			end
		end)
	)
	table.insert(
		liste,
		character.AncestryChanged:Connect(function()
			if character:IsDescendantOf(game) then
				warImSpiel = true
			elseif warImSpiel then
				-- Figur wurde entfernt (z. B. Respawn): nicht mehr beobachten
				trenne(character)
				vergissAvatar(character)
			end
		end)
	)
	table.insert(
		liste,
		character.Destroying:Connect(function()
			trenne(character)
			vergissAvatar(character)
		end)
	)
	verbindungen[character] = liste
end

-- Abschnitt: Figur bauen ------------------------------------------------------------------------

local function huellenStil(farbe: Color3): Stil
	return {
		farbe = farbe,
		material = MASSE.Huelle.material,
		transparenz = MASSE.Huelle.transparenz,
		reflexion = MASSE.Huelle.reflexion,
		schatten = true,
	}
end

local function flachStil(farbe: Color3, transparenz: number?): Stil
	return { farbe = farbe, material = Enum.Material.SmoothPlastic, transparenz = transparenz or 0, schatten = false }
end

-- Tropfen-Körper (drei Hüllen), Kerne, Luftblasen, Glanzflecke
local function baueKoerper(bau: Bau, teil: (string) -> BasePart)
	local H = bau.H
	local stil = huellenStil(bau.farbe)
	for _, k in MASSE.Koerper do
		local ziel = CFrame.new(wurzelPunkt(bau, k.mitte))
		local p = anR15(bau, k.name, teil(k.haft), ziel, k.groesse * H, stil, k.gewicht)
		bau.huellen[k.name] = { teil = p, ha = k.groesse * (H / 2) }
	end

	local kern: Stil = {
		farbe = kernFarbe(bau.farbe),
		material = MASSE.Kern.material,
		transparenz = MASSE.Kern.transparenz,
		schatten = false,
	}
	for _, k in MASSE.Kerne do
		local h = bau.huellen[k.traeger]
		if h then
			local m = k.mitte * H
			anGelee(bau, k.traeger .. "Kern", h.teil, CFrame.new(m.X, m.Y, -m.Z), k.groesse * H, kern, 0)
		end
	end

	for _, b in MASSE.Blasen do
		local h = bau.huellen[b.traeger]
		if h then
			local cf = aufOberflaeche(h.ha, b.u, b.v, b.raus * H)
			local d = b.groesse * H
			anGelee(
				bau,
				"Blase",
				h.teil,
				cf,
				Vector3.new(d, d, d),
				flachStil(MASSE.Farben.Blase, b.transparenz),
				b.gewicht
			)
		end
	end

	local kopf = bau.huellen.Kopf
	if kopf then
		for i, g in MASSE.Glanz do
			local cf = aufOberflaeche(kopf.ha, g.u, g.v, g.raus * H, g.drehung)
			anGelee(bau, "Glanz" .. i, kopf.teil, cf, g.groesse * H, flachStil(MASSE.Farben.Glanz, g.transparenz), 0)
		end
	end
end

-- Augen, Brauen, Mund, Bäckchen auf der Kopf-Hülle. gesicht: nil/"normal", "cool" oder "frech".
-- ohneBrauen: ein Hut oder eine Frisur verdeckt die Stirn.
local function baueGesicht(bau: Bau, gesicht: string?, ohneBrauen: boolean?)
	local kopf = bau.huellen.Kopf
	if not kopf then
		return
	end
	local H = bau.H
	local G = MASSE.Gesicht
	local F = MASSE.Farben
	local art = if gesicht then MASSE.Gesichter[gesicht] else nil

	for i, seite in { -1, 1 } do
		-- Augapfel (beim coolen Gesicht flacher: halb geschlossen)
		local A = G.Auge
		local augeGroesse = A.groesse
		if art then
			augeGroesse = Vector3.new(A.groesse.X, A.groesse.Y * art.augeHoehe, A.groesse.Z)
		end
		local cfAuge = aufOberflaeche(kopf.ha, seite * A.u, A.v, A.raus * H)
		local auge, augeMesh =
			anGelee(bau, "Auge", kopf.teil, cfAuge, augeGroesse * H, flachStil(F.Augapfel), A.gewicht)
		CollectionService:AddTag(augeMesh, "GlibbAuge")
		augeMesh:SetAttribute("Seite", seite)

		-- Pupille auf dem Augapfel, leicht zur Nase hin
		local P = G.Pupille
		local pupilleGroesse = P.groesse
		if augeGroesse.Y < A.groesse.Y then
			pupilleGroesse = Vector3.new(P.groesse.X, math.min(P.groesse.Y, augeGroesse.Y * 0.75), P.groesse.Z)
		end
		local cfPupille = aufOberflaeche(augeGroesse * (H / 2), -seite * P.u, P.v, P.raus * H)
		local pupille = anGelee(bau, "Pupille", auge, cfPupille, pupilleGroesse * H, flachStil(F.Pupille), 0)

		-- Glanzpunkt auf der Pupille (bei beiden Augen auf derselben Seite)
		local L = G.Augenglanz
		local cfGlanz = aufOberflaeche(pupilleGroesse * (H / 2), L.u, L.v, L.raus * H)
		anGelee(bau, "Augenglanz", pupille, cfGlanz, L.groesse * H, flachStil(F.Augenglanz), 0)

		-- Braue (fehlt unter Hut oder Frisur)
		local B = G.Braue
		if not ohneBrauen then
			local braueV = B.v
			local drehung = B.drehung
			if art then
				braueV = art.braueV + (if art.braueHoch then art.braueHoch[i] else 0)
				drehung = art.braueDrehung[i]
			end
			local cfBraue = aufOberflaeche(kopf.ha, seite * B.u, braueV, B.raus * H, seite * drehung, B.neigung)
			local _, braueMesh = anGelee(bau, "Braue", kopf.teil, cfBraue, B.groesse * H, flachStil(F.Braue), 0.2)
			CollectionService:AddTag(braueMesh, "GlibbBraue")
			braueMesh:SetAttribute("Seite", seite)
		end

		-- Bäckchen
		local W = G.Baeckchen
		local cfBacke = aufOberflaeche(kopf.ha, seite * W.u, W.v, W.raus * H)
		anGelee(
			bau,
			"Baeckchen",
			kopf.teil,
			cfBacke,
			W.groesse * H,
			flachStil(baeckchenFarbe(bau.farbe), W.transparenz),
			0
		)
	end

	local M = G.Mund
	local cfMund = aufOberflaeche(kopf.ha, M.u, M.v, M.raus * H, 0, M.neigung)
	local _, mundMesh = anGelee(bau, "Mund", kopf.teil, cfMund, M.groesse * H, flachStil(F.Mund), 0)
	CollectionService:AddTag(mundMesh, "GlibbMund")
end

-- Ärmchen mit Fäustlingen und Stummelfüße
local function baueGlieder(bau: Bau, teil: (string) -> BasePart)
	local H = bau.H
	local stil = huellenStil(bau.farbe)
	local A = MASSE.Arm
	local F = MASSE.Faeustling
	local winkel = math.rad(A.winkel)

	for _, seite in { -1, 1 } do
		local vorsilbe = if seite > 0 then "Right" else "Left"

		-- Arm-Linie in H-Einheiten (rechts, hoch, vorne): Schulter -> Mitte -> Ende
		local schulter = Vector3.new(seite * (halbBreite(A.schulterHoehe) - A.einzug), A.schulterHoehe, 0)
		local richtung = Vector3.new(seite * math.sin(winkel), -math.cos(winkel), 0)
		local mitte = schulter + richtung * (A.laenge / 2)
		local ende = schulter + richtung * A.laenge
		-- Lokale Y-Achse des Ellipsoids zeigt den Arm entlang zur Schulter
		local dreh = CFrame.Angles(0, 0, seite * winkel)
		local stueck = A.laenge / 2 + A.ueberlappung

		local oben = CFrame.new(wurzelPunkt(bau, (schulter + mitte) / 2)) * dreh
		anR15(
			bau,
			"Arm",
			teil(vorsilbe .. "UpperArm"),
			oben,
			Vector3.new(A.dicke, stueck, A.tiefe) * H,
			stil,
			A.gewichtOben
		)

		local unten = CFrame.new(wurzelPunkt(bau, (mitte + ende) / 2)) * dreh
		anR15(
			bau,
			"Arm",
			teil(vorsilbe .. "LowerArm"),
			unten,
			Vector3.new(A.dicke * 0.95, stueck, A.tiefe * 0.95) * H,
			stil,
			A.gewichtUnten
		)

		local hand = CFrame.new(wurzelPunkt(bau, ende + richtung * F.ueberstand)) * dreh
		anR15(bau, "Faeustling", teil(vorsilbe .. "Hand"), hand, F.groesse * H, stil, F.gewicht)

		-- Stummelfuß: unter dem R15-Fuß, etwas nach vorne und außen
		local S = MASSE.Fuss
		local fussTeil = bau.character:FindFirstChild(vorsilbe .. "Foot")
		local fussX = seite * 0.12 * H
		local fussZ = 0
		if fussTeil and fussTeil:IsA("BasePart") then
			local l = lage(bau, fussTeil)
			fussX = l.X
			fussZ = l.Z
		end
		local fussPos =
			Vector3.new(fussX + seite * S.aussen * H, bau.boden + (S.hebung + S.groesse.Y / 2) * H, fussZ - S.vorne * H)
		bau.fuesse[seite] =
			anR15(bau, "Fuss", teil(vorsilbe .. "Foot"), CFrame.new(fussPos), S.groesse * H, stil, S.gewicht)
	end
end

-- Tropfen-Locke oben auf der Kopf-Hülle
local function baueLocke(bau: Bau)
	local kopf = bau.huellen.Kopf
	if not kopf then
		return
	end
	local H = bau.H
	local stil = huellenStil(bau.farbe)
	local l1, l2 = MASSE.Locke[1], MASSE.Locke[2]
	local m1, m2 = l1.mitte * H, l2.mitte * H
	local k = l1.kippung
	local versatz = CFrame.new(m1.X, m1.Y, -m1.Z) * CFrame.Angles(math.rad(k.X), math.rad(k.Y), math.rad(k.Z))
	local locke = anGelee(bau, "Locke", kopf.teil, versatz, l1.groesse * H, stil, MASSE.LockeGewicht)
	-- die kleine Kugel hängt an der Locke selbst (Versatz relativ zur Locke)
	local relativ = versatz:Inverse() * CFrame.new(m2.X, m2.Y, -m2.Z)
	anGelee(bau, "Locke", locke, relativ, l2.groesse * H, stil, 0)
end

local KLEID_MATERIAL = {
	Stoff = Enum.Material.Fabric,
	Metall = Enum.Material.Metal,
	Neon = Enum.Material.Neon,
}

-- Ein Kleidungsteil (Form aus KleidungDaten) an einem Träger-Teil. versatz im Raum des Trägers.
local function kleidTeil(bau: Bau, kat: string, t: Kleidung.Teil, traeger: BasePart, versatz: CFrame)
	local H = bau.H
	local g = Vector3.new(t.groesse[1], t.groesse[2], t.groesse[3]) * H
	local p: BasePart
	if t.form == "Zylinder" then
		-- Roblox-Zylinder liegen längs der X-Achse: hinstellen. Durchmesser groesse[1], Höhe groesse[2]
		local zyl = Instance.new("Part")
		zyl.Shape = Enum.PartType.Cylinder
		zyl.Size = Vector3.new(math.max(g.Y, 0.05), math.max(g.X, 0.05), math.max(g.X, 0.05))
		versatz *= CFrame.Angles(0, 0, math.rad(90))
		p = zyl
	else
		local teilNeu = Instance.new("Part")
		teilNeu.Size = Vector3.new(1, 1, 1)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = if t.form == "Block"
			then Enum.MeshType.Brick
			elseif t.form == "Keil" then Enum.MeshType.Wedge
			else Enum.MeshType.Sphere
		mesh.Scale = g
		mesh.Parent = teilNeu
		p = teilNeu
	end
	p.Name = "Kleid"
	p.Color = Kleidung.farbe(t.farbe)
	p.Material = KLEID_MATERIAL[t.mat or ""] or Enum.Material.SmoothPlastic
	p.Transparency = t.durchsicht or 0
	p.Reflectance = if t.mat == "Metall" then 0.15 else 0
	p.CastShadow = false
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CFrame = traeger.CFrame * versatz
	p:SetAttribute("GlibbTeil", true)
	p:SetAttribute("Kleidung", kat)
	schweisse(p, traeger, versatz, 0)
	p.Parent = bau.ordner
	bau.anzahl += 1
end

-- Kleidung aus dem Kleiderschrank an die Hüllen hängen (wackelt mit dem Gelee)
local function baueKleidung(bau: Bau, nummern: { number })
	local H = bau.H
	for _, nr in nummern do
		local s = Kleidung.stueck(nr)
		if s then
			for _, t in s.teile do
				local d = t.dreh or { 0, 0, 0 }
				-- Daten: vorne = +z; Roblox: vorne = -Z (Spiegelung dreht X- und Y-Drehung um)
				local dreh = CFrame.Angles(math.rad(-d[1]), math.rad(-d[2]), math.rad(d[3]))
				if t.an == "Fuss" then
					for seite, fuss in bau.fuesse do
						local v = CFrame.new(t.pos[1] * seite * H, t.pos[2] * H, -t.pos[3] * H) * dreh
						kleidTeil(bau, s.kat, t, fuss, v)
					end
				else
					local h = bau.huellen[t.an]
					if h then
						kleidTeil(bau, s.kat, t, h.teil, CFrame.new(t.pos[1] * H, t.pos[2] * H, -t.pos[3] * H) * dreh)
					end
				end
			end
		end
	end
end

-- Wo der Avatar-Schmuck am Glibb-Kopf sitzt: Attachment-Name -> Punkt relativ zur Kopf-Hülle (in H,
-- Roblox-Richtungen, vorne = -Z). Passt zu den Maßen der Kleiderschrank-Hüte und -Brillen.
local AVATAR_ZIEL: { [string]: Vector3 } = {
	HatAttachment = Vector3.new(0, 0.29, 0),
	HairAttachment = Vector3.new(0, 0.29, 0),
	FaceFrontAttachment = Vector3.new(0, 0.1, -0.33),
	FaceCenterAttachment = Vector3.new(0, 0.1, 0),
	NeckAttachment = Vector3.new(0, -0.27, 0),
}
local AVATAR_SKALA = 0.4 -- Vergrößerung je Stud Figurhöhe (der Glibb-Kopf ist viel größer als ein R15-Kopf)

-- Ein Schmuckstück (Kopie der Vorlage) vergrößern und an die Kopf-Hülle schweißen
local function avatarTeil(bau: Bau, vorlage: Accessory, kat: string): boolean
	local kopf = bau.huellen.Kopf
	local griff = vorlage:FindFirstChild("Handle")
	if not kopf or not (griff and griff:IsA("BasePart")) then
		return false
	end
	local anker: Attachment? = nil
	for _, a in griff:GetChildren() do
		if a:IsA("Attachment") and AVATAR_ZIEL[a.Name] then
			anker = a
			break
		end
	end
	if not anker then
		return false
	end
	local zielName = anker.Name
	local kopie = vorlage:Clone()
	local teil = kopie:FindFirstChild("Handle") :: BasePart
	local a = teil:FindFirstChild(zielName) :: Attachment
	local k = math.clamp(AVATAR_SKALA * bau.H, 0.8, 4)
	-- alte Schweißnähte des Accessoires weg, alles vergrößern
	for _, d in teil:GetDescendants() do
		if d:IsA("JointInstance") or d:IsA("WeldConstraint") then
			d:Destroy()
		elseif d:IsA("SpecialMesh") then
			d.Scale *= k
			d.Offset *= k
		elseif d:IsA("Attachment") then
			d.Position *= k
		end
	end
	teil.Size *= k
	teil.Name = "AvatarSchmuck"
	teil.Anchored = false
	teil.CanCollide = false
	teil.CanQuery = false
	teil.CanTouch = false
	teil.Massless = true
	teil.CastShadow = false
	teil:SetAttribute("GlibbTeil", true)
	teil:SetAttribute("Kleidung", kat)
	local versatz = CFrame.new(AVATAR_ZIEL[zielName] * bau.H) * a.CFrame:Inverse()
	teil.CFrame = kopf.teil.CFrame * versatz
	schweisse(teil, kopf.teil, versatz, 0)
	teil.Parent = bau.ordner
	kopie:Destroy() -- nur der Griff bleibt (ein Accessory im Glibb würde Roblox selbst anschweißen)
	bau.anzahl += 1
	return true
end

-- Avatar-Schmuck anbringen, außer in Kategorien, in denen Kleiderschrank-Kleidung getragen wird.
-- Gibt zurück, ob etwas auf dem Kopf sitzt (dann keine Locke).
local function baueAvatarSchmuck(bau: Bau, vorlagen: { Accessory }?, belegt: { [string]: boolean }): boolean
	local aufKopf = false
	for _, v in vorlagen or {} do
		local kat = avatarArt(v)
		if kat and not belegt[kat] then
			local ok, fertig = pcall(avatarTeil, bau, v, kat)
			if ok and fertig and kat == "Kopf" then
				aufKopf = true
			elseif not ok then
				warn("[Glibb] Avatar-Schmuck: " .. tostring(fertig))
			end
		end
	end
	return aufKopf
end

-- Verwandelt eine R15-Figur (Spieler oder NPC) in einen Glibb. farbe: Standard Config.Farben.Glibb.
-- aussehen (optional): Kleidung aus dem Kleiderschrank und Gesicht (siehe Shared/Kleidung.luau).
-- Darf mehrfach aufgerufen werden (z. B. für eine neue Farbe): die alte Hülle wird ersetzt.
function Glibb.verwandle(character: Model, farbe: Color3?, aussehen: Kleidung.Aussehen?)
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10)
	local wurzel = character:WaitForChild("HumanoidRootPart", 5)
	local unten = character:WaitForChild("LowerTorso", 5)
	local oben = character:WaitForChild("UpperTorso", 5)
	local kopf = character:WaitForChild("Head", 5)
	if
		not (humanoid and humanoid:IsA("Humanoid"))
		or not (wurzel and wurzel:IsA("BasePart"))
		or not (unten and unten:IsA("BasePart"))
		or not (oben and oben:IsA("BasePart"))
		or not (kopf and kopf:IsA("BasePart"))
	then
		warn("[Glibb] Figur ist kein R15-Rig. Bitte in den Spieleinstellungen unter Avatar R15 einstellen.")
		return
	end
	local farbeFertig: Color3 = if typeof(farbe) == "Color3" then farbe else Config.Farben.Glibb

	local alt = character:FindFirstChild("GlibbKoerper")
	if alt then
		alt:Destroy()
	end
	aufraeumen(character)
	beobachteNachladen(character)

	local ordner = Instance.new("Folder")
	ordner.Name = "GlibbKoerper"

	local bau: Bau = {
		character = character,
		ordner = ordner,
		wurzel = wurzel,
		H = MASSE.ErsatzHoehe,
		boden = -3,
		lagen = ruheLagen(character, wurzel),
		farbe = farbeFertig,
		huellen = {},
		fuesse = {},
		anzahl = 0,
	}
	bau.H, bau.boden = figurMasse(bau, humanoid, kopf)

	-- Fehlende Teile hängen ersatzweise am Rumpf
	local function teil(name: string): BasePart
		local ersatz = if string.find(name, "Leg")
				or string.find(name, "Foot")
				or name == "LowerTorso"
			then unten
			else oben
		return holeTeil(character, name, ersatz)
	end

	-- Was die Kleidung verdeckt (Hut über den Brauen, Frisur statt Locke)
	local kleidung = if aussehen and type(aussehen.kleidung) == "table" then aussehen.kleidung else {}
	local verdeckt: { [string]: boolean } = {}
	local belegt: { [string]: boolean } = {} -- Kategorien mit Kleiderschrank-Kleidung
	for _, nr in kleidung do
		local s = Kleidung.stueck(nr)
		if s then
			belegt[s.kat] = true
		end
		if s and s.verdeckt then
			for _, was in s.verdeckt do
				verdeckt[was] = true
			end
		end
	end

	baueKoerper(bau, teil)
	baueGesicht(bau, if aussehen then aussehen.gesicht else nil, verdeckt.Brauen)
	baueGlieder(bau, teil)
	baueKleidung(bau, kleidung)
	local avatarKopf = baueAvatarSchmuck(bau, avatarVorlagen[character], belegt)
	if not verdeckt.Locke and not avatarKopf then
		baueLocke(bau)
	end
	if bau.anzahl > 90 then
		warn("[Glibb] Mehr Teile als geplant: " .. bau.anzahl)
	end

	character:SetAttribute("Glibb", true)
	character:SetAttribute("GlibbFarbe", farbeFertig)
	ordner.Parent = character
end

-- Abschnitt: Spawnen ----------------------------------------------------------------------------

local beimSpawnenListe: { (Player, Model) -> () } = {}
-- Liefert Farbe und Kleidung eines Spielers (setzt Kleiderschrank.luau), sonst Standard-Glibb
local aussehenQuelle: ((Player) -> Kleidung.Aussehen?)? = nil

local function aussehenVon(player: Player): Kleidung.Aussehen?
	if not aussehenQuelle then
		return nil
	end
	local ok, a = pcall(aussehenQuelle, player)
	return if ok and type(a) == "table" then a else nil
end

-- Eigener Roblox-Avatar (einmal je Spieler geladen): Schmuck-Listen und Hautfarbe.
-- In Studio-Tests mit negativer UserId oder ohne Netz bleibt das leer (normaler blauer Glibb).
type Avatar = { hat: string, hair: string, face: string, neck: string, farbe: Color3? }
local avatare: { [Player]: Avatar | false } = {}

local function avatarVon(player: Player): Avatar?
	local a = avatare[player]
	if a ~= nil then
		return a or nil
	end
	avatare[player] = false
	if player.UserId <= 0 then
		return nil
	end
	local ok, d = pcall(function()
		return Players:GetHumanoidDescriptionFromUserId(player.UserId)
	end)
	if not ok or typeof(d) ~= "Instance" then
		return nil -- ohne Avatar: normaler Glibb (kein warn, das passiert in Tests und offline ständig)
	end
	local neu: Avatar = {
		hat = d.HatAccessory,
		hair = d.HairAccessory,
		face = d.FaceAccessory,
		neck = d.NeckAccessory,
		farbe = d.HeadColor,
	}
	d:Destroy()
	avatare[player] = neu
	-- für den Kleiderschrank (Sorte "Mein Avatar" zeigt diese Farbe)
	player:SetAttribute("AvatarFarbe", neu.farbe)
	return neu
end

-- Hautfarbe des Avatars (nil = unbekannt), für Sorte "Mein Avatar" bzw. ohne gewählte Sorte
function Glibb.avatarFarbe(player: Player): Color3?
	local a = avatare[player]
	return if a then a.farbe else nil
end

local function beschreibung(player: Player?): HumanoidDescription
	local d = Instance.new("HumanoidDescription")
	local farbe = Config.Farben.Glibb
	local avatar = if player then avatarVon(player) else nil
	if avatar then
		-- nur Schmuck, der zum Glibb passt (keine Kleidung, Rücken- oder Hüftteile)
		d.HatAccessory = avatar.hat
		d.HairAccessory = avatar.hair
		d.FaceAccessory = avatar.face
		d.NeckAccessory = avatar.neck
	end
	d.HeadColor = farbe
	d.TorsoColor = farbe
	d.LeftArmColor = farbe
	d.RightArmColor = farbe
	d.LeftLegColor = farbe
	d.RightLegColor = farbe
	d.HeightScale = 0.9
	d.BodyTypeScale = 0
	d.ProportionScale = 0
	return d
end

-- Merker fürs Sicherheitsnetz (siehe unten), damit niemand doppelt gespawnt wird
local spawnLaeuft: { [Player]: boolean } = {} -- LoadCharacter läuft gerade (wartet)
local neustartGeplant: { [Player]: Model | boolean } = {} -- Neu-Spawn kommt schon (für diese Figur)

local function spawne(player: Player)
	if not player.Parent then
		return
	end
	spawnLaeuft[player] = true
	local ok, fehler = pcall(function()
		player:LoadCharacterWithHumanoidDescription(beschreibung(player))
	end)
	if not ok then
		warn("[Glibb] Figur mit Beschreibung laden fehlgeschlagen: " .. tostring(fehler))
		ok, fehler = pcall(function()
			player:LoadCharacter()
		end)
		if not ok then
			warn("[Glibb] Figur laden fehlgeschlagen: " .. tostring(fehler))
		end
	end
	spawnLaeuft[player] = nil
end

-- Nach Players.RespawnTime neu spawnen, falls der Spieler dann noch diese Figur hat
local function neuSpawnenSpaeter(player: Player, character: Model?)
	local merker: Model | boolean = character or true
	if neustartGeplant[player] == merker then
		return -- für diese Figur schon geplant
	end
	neustartGeplant[player] = merker
	task.delay(Players.RespawnTime, function()
		if neustartGeplant[player] == merker then
			neustartGeplant[player] = nil
		end
		if player.Parent and player.Character == character and not spawnLaeuft[player] then
			spawne(player)
		end
	end)
end

-- Körperfarbe: gewählte Gelee-Sorte, sonst Hautfarbe des Avatars, sonst Blaubeere
local function farbeVon(player: Player, aussehen: Kleidung.Aussehen?): Color3
	if aussehen and aussehen.farbe then
		return aussehen.farbe
	end
	return Glibb.avatarFarbe(player) or Config.Farben.Glibb
end

local function beiFigur(player: Player, character: Model)
	local aussehen = aussehenVon(player)
	local farbe = farbeVon(player, aussehen)
	local ok, fehler = pcall(Glibb.verwandle, character, farbe, aussehen)
	if not ok then
		warn("[Glibb] Verwandeln fehlgeschlagen: " .. tostring(fehler))
	end

	for _, fn in beimSpawnenListe do
		task.spawn(fn, player, character)
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		-- Beim Tod nicht alle Gelenke lösen: sonst fällt die Gelee-Hülle (Welds) durch den Boden
		pcall(function()
			humanoid.BreakJointsOnDeath = false
		end)
		humanoid.Died:Connect(function()
			neuSpawnenSpaeter(player, character)
		end)
	end
end

-- Sicherheitsnetz: Fällt eine Figur in die Leere, entfernt Roblox ihre Teile. Ohne Died käme der
-- Spieler nie zurück (CharacterAutoLoads ist aus). Deshalb jede Sekunde nachsehen.
local function leereHoehe(): number
	local ok, hoehe = pcall(function()
		return workspace.FallenPartsDestroyHeight
	end)
	return if ok and type(hoehe) == "number" then hoehe else -500
end

local function pruefeFigur(player: Player)
	if spawnLaeuft[player] or neustartGeplant[player] then
		return -- Spawn läuft schon oder ist geplant
	end
	local character = player.Character
	if not character then
		neuSpawnenSpaeter(player, nil)
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or not character:IsDescendantOf(workspace) then
		neuSpawnenSpaeter(player, character) -- Figur kaputt oder aus der Welt genommen
		return
	end
	if humanoid.Health <= 0 then
		neuSpawnenSpaeter(player, character) -- tot, aber kein Neu-Spawn geplant
		return
	end
	local wurzel = character:FindFirstChild("HumanoidRootPart")
	local y = if wurzel and wurzel:IsA("BasePart") and wurzel:IsDescendantOf(workspace) then wurzel.Position.Y else nil
	if y == nil or y ~= y or y < leereHoehe() + 25 then
		humanoid.Health = 0 -- der Died-Handler oben spawnt neu
	end
end

local function spielerDazu(player: Player)
	player.CharacterAdded:Connect(function(character)
		beiFigur(player, character)
	end)
	-- Nachgeladene Hüte/Kleidung des Avatars wieder entfernen
	player.CharacterAppearanceLoaded:Connect(function(character)
		if character:GetAttribute("Glibb") == true then
			if aufraeumen(character) and nachAvatarSchmuck then
				nachAvatarSchmuck(character)
			end
		end
	end)
	player.AncestryChanged:Connect(function()
		if not player.Parent then
			avatare[player] = nil
		end
	end)
	task.spawn(spawne, player)
end

-- Kleiderschrank: Quelle für Farbe und Kleidung der Spieler
function Glibb.setzeAussehenQuelle(fn: (Player) -> Kleidung.Aussehen?)
	aussehenQuelle = fn
end

-- Die aktuelle Figur eines Spielers neu einkleiden (nach dem Umziehen im Kleiderschrank).
-- true, wenn es geklappt hat.
function Glibb.neuEinkleiden(player: Player): boolean
	local character = player.Character
	if not character or character:GetAttribute("Glibb") ~= true then
		return false
	end
	local aussehen = aussehenVon(player)
	local farbe = farbeVon(player, aussehen)
	local ok, fehler = pcall(Glibb.verwandle, character, farbe, aussehen)
	if not ok then
		warn("[Glibb] Neu einkleiden fehlgeschlagen: " .. tostring(fehler))
	end
	return ok
end

-- Avatar-Schmuck kam erst nach dem Verwandeln an: einmal neu einkleiden (nicht während eines Jobs,
-- dort hängen Job-Teile an der alten Hülle; dann eben ohne Schmuck bis zum nächsten Umziehen)
local einkleidenGeplant: { [Model]: boolean } = {}
nachAvatarSchmuck = function(character: Model)
	local player = Players:GetPlayerFromCharacter(character)
	if not player or einkleidenGeplant[character] or character:GetAttribute("Glibb") ~= true then
		return
	end
	einkleidenGeplant[character] = true
	task.delay(0.2, function()
		einkleidenGeplant[character] = nil
		if player.Character == character and not player:GetAttribute("JobArt") then
			Glibb.neuEinkleiden(player)
		end
	end)
end

-- Registriert eine Funktion, die bei jedem (Neu-)Spawn eines Glibbs aufgerufen wird
function Glibb.beimSpawnen(fn: (Player, Model) -> ())
	table.insert(beimSpawnenListe, fn)
end

function Glibb.init()
	-- Wir laden die Figuren selbst, damit jeder Glibb gleich aussieht
	Players.CharacterAutoLoads = false
	Players.PlayerAdded:Connect(spielerDazu)
	for _, player in Players:GetPlayers() do
		spielerDazu(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		spawnLaeuft[player] = nil
		neustartGeplant[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in Players:GetPlayers() do
				local ok, fehler = pcall(pruefeFigur, player)
				if not ok then
					warn("[Glibb] Sicherheitsnetz: " .. tostring(fehler))
				end
			end
		end
	end)
end

return Glibb
