-- Kleiderschrank: Katalog der Kleidung, Gelee-Sorten (Körperfarben) und Gesichter.
--
-- Die Teile selbst (Maße, Farben) stehen in KleidungDaten.luau. Hier kommen Nachschlagen, Preise der
-- Sorten und Gesichter und die Umrechnung "was trägt ein Glibb" <-> Zahlen im Spielstand dazu.
--
-- Gespeichert wird alles im Fortschritt des Spielstands (PlayerData, nur ganze Zahlen):
--   Kleid<nr>   = 1   Kleidungsstück gekauft
--   Sorte<nr>   = 1   Gelee-Sorte gekauft (Sorte 1 Blaubeere und 9 "Mein Avatar" hat jeder)
--   Gesicht<nr> = 1   Gesicht gekauft (Gesicht 1 Normal hat jeder)
--   Traegt<Kat> = nr  angezogen in dieser Kategorie (0 = nichts)
--   TraegtSorte = nr, TraegtGesicht = nr

local Daten = require(script.Parent.KleidungDaten)

local Kleidung = {}

export type Teil = {
	an: string,
	form: string,
	pos: { number },
	groesse: { number },
	farbe: string,
	dreh: { number }?,
	mat: string?,
	durchsicht: number?,
}
export type Stueck = {
	nr: number,
	id: string,
	name: string,
	kat: string,
	preis: number,
	verdeckt: { string }?,
	teile: { Teil },
}
-- Was ein Glibb trägt: Liste der Kleidungs-Nummern, Körperfarbe und Gesicht
export type Aussehen = {
	kleidung: { number },
	farbe: Color3?,
	gesicht: string?,
}

Kleidung.KATEGORIEN = Daten.kategorien :: { string }
Kleidung.KATEGORIE_NAMEN = {
	Kopf = "Hüte und Frisuren",
	Ohren = "Kopfhörer",
	Brille = "Brillen",
	Hals = "Schal, Fliege, Kette",
	Oberteil = "Oberteile",
	Ruecken = "Rücken",
	Schuhe = "Schuhe",
}
Kleidung.STUECKE = Daten.teile :: { Stueck }

local nachNr: { [number]: Stueck } = {}
for _, s in Kleidung.STUECKE do
	assert(nachNr[s.nr] == nil, "Kleidung: Nummer doppelt " .. s.nr)
	nachNr[s.nr] = s
end

function Kleidung.stueck(nr: number): Stueck?
	return nachNr[nr]
end

-- Gelee-Sorten: Körperfarbe des Glibbs. nr fest (wird gespeichert).
Kleidung.SORTEN = {
	{ nr = 1, name = "Blaubeere", farbe = Color3.fromRGB(64, 140, 255), preis = 0 },
	{ nr = 2, name = "Minze", farbe = Color3.fromRGB(63, 217, 166), preis = 150 },
	{ nr = 3, name = "Erdbeere", farbe = Color3.fromRGB(255, 93, 125), preis = 150 },
	{ nr = 4, name = "Zitrone", farbe = Color3.fromRGB(255, 210, 58), preis = 150 },
	{ nr = 5, name = "Traube", farbe = Color3.fromRGB(155, 107, 255), preis = 150 },
	{ nr = 6, name = "Orange", farbe = Color3.fromRGB(255, 146, 56), preis = 150 },
	{ nr = 7, name = "Cola", farbe = Color3.fromRGB(168, 103, 58), preis = 250 },
	{ nr = 8, name = "Lakritz", farbe = Color3.fromRGB(60, 63, 115), preis = 250 },
	-- Hautfarbe des eigenen Roblox-Avatars (Glibb.luau), gratis; ohne gewählte Sorte ist sie Standard
	{ nr = 9, name = "Mein Avatar", farbe = nil :: Color3?, preis = 0, avatar = true },
}
Kleidung.AVATAR_SORTE = 9

-- Gesichter: verändern Augen und Brauen (Glibb.luau). nr fest.
Kleidung.GESICHTER = {
	{ nr = 1, id = "normal", name = "Normal", preis = 0 },
	{ nr = 2, id = "cool", name = "Cool", preis = 100 },
	{ nr = 3, id = "frech", name = "Frech", preis = 100 },
}

function Kleidung.sorte(nr: number)
	for _, s in Kleidung.SORTEN do
		if s.nr == nr then
			return s
		end
	end
	return nil
end

function Kleidung.gesicht(nr: number)
	for _, g in Kleidung.GESICHTER do
		if g.nr == nr then
			return g
		end
	end
	return nil
end

function Kleidung.farbe(hex: string): Color3
	local ok, c = pcall(Color3.fromHex, hex)
	return if ok then c else Color3.new(1, 1, 1)
end

local MATERIAL = {
	Stoff = Enum.Material.Fabric,
	Metall = Enum.Material.Metal,
	Neon = Enum.Material.Neon,
}

-- Baut ein Kleidungsteil (ohne Parent, nicht verankert) für eine Figur der Höhe H.
-- Gibt das Teil und seine Lage relativ zum Träger zurück (Hüllenmitte bzw. Fuß; Roblox-Richtungen,
-- vorne = -Z). seite = -1 spiegelt nach links (Schuhe). Benutzt vom Server (Glibb.luau) und von der
-- Vorschau im Kleiderschrank.
function Kleidung.baueTeil(t: Teil, H: number, seite: number?): (BasePart, CFrame)
	local d = t.dreh or { 0, 0, 0 }
	-- Daten: vorne = +z; Roblox: vorne = -Z (Spiegelung dreht X- und Y-Drehung um)
	local dreh = CFrame.Angles(math.rad(-d[1]), math.rad(-d[2]), math.rad(d[3]))
	local versatz = CFrame.new(t.pos[1] * (seite or 1) * H, t.pos[2] * H, -t.pos[3] * H) * dreh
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
	p.Material = MATERIAL[t.mat or ""] or Enum.Material.SmoothPlastic
	p.Transparency = t.durchsicht or 0
	p.Reflectance = if t.mat == "Metall" then 0.15 else 0
	p.CastShadow = false
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	return p, versatz
end

-- Aus den Fortschritt-Zahlen (getFortschritt(name) -> Zahl) das Aussehen bauen.
-- Ungültiges (nicht gekauft, unbekannt) wird übersprungen.
function Kleidung.ausFortschritt(hole: (string) -> number): Aussehen
	local liste = {}
	for _, kat in Kleidung.KATEGORIEN do
		local nr = hole("Traegt" .. kat)
		local s = nachNr[nr]
		if s and s.kat == kat and hole("Kleid" .. nr) >= 1 then
			table.insert(liste, nr)
		end
	end
	local sorte = Kleidung.sorte(hole("TraegtSorte"))
	if sorte and sorte.nr ~= 1 and sorte.preis > 0 and hole("Sorte" .. sorte.nr) < 1 then
		sorte = nil
	end
	local gesicht = Kleidung.gesicht(hole("TraegtGesicht"))
	if gesicht and gesicht.nr ~= 1 and hole("Gesicht" .. gesicht.nr) < 1 then
		gesicht = nil
	end
	return {
		kleidung = liste,
		farbe = if sorte then sorte.farbe else nil,
		gesicht = if gesicht then gesicht.id else nil,
	}
end

-- Zufälliges Aussehen für Bewohner (0 bis 3 Stücke aus verschiedenen Kategorien)
function Kleidung.zufall(rng: Random): Aussehen
	local liste = {}
	local kats = table.clone(Kleidung.KATEGORIEN)
	local anzahl = rng:NextInteger(0, 3)
	for _ = 1, anzahl do
		if #kats == 0 then
			break
		end
		local kat = table.remove(kats, rng:NextInteger(1, #kats))
		local passend = {}
		for _, s in Kleidung.STUECKE do
			if s.kat == kat then
				table.insert(passend, s.nr)
			end
		end
		if #passend > 0 then
			table.insert(liste, passend[rng:NextInteger(1, #passend)])
		end
	end
	local gesichter = { "normal", "normal", "cool", "frech" }
	return { kleidung = liste, gesicht = gesichter[rng:NextInteger(1, #gesichter)] }
end

return Kleidung
