-- Zuhause: jeder Spieler bekommt in der Glibbwiese ein eigenes Grundstück mit Haus (Werte in Config.Zuhause).
--
-- * Beim Betreten (sobald die Daten geladen sind) bekommt der Spieler das erste freie Grundstück. Das
--   Namensschild zeigt seinen Namen, das Haus steht in seiner gespeicherten Stufe und Farbe.
-- * Das Haus wächst in Stufen (Hütte, Häuschen, Villa). An der Haustür: "Ausbauen" (kostet Perlen) und
--   "Farbe" (wechselt die Wandfarbe, gratis). Beide Prompts sieht nur der Besitzer (Jobs.besitzerPrompt).
-- * Wer geht, dessen Haus verschwindet, das Grundstück ist wieder frei ("Frei" auf dem Schild).
-- * Tagesgeschenk: Jeden Tag (UTC) einmal Perlen aus dem eigenen Briefkasten, Serie bis 7 Tage (Fahne oben = da).
-- * Gespeichert im Fortschritt: "HausStufe" (0 = noch nie gesetzt = Hütte) und "HausFarbe" (Nummer in
--   Config.HausFarben).
-- * Spieler-Attribute für den Bildschirm (src/client/Zuhause.luau, Knopf "Nach Hause"):
--     ZuhauseNr  (number)   Nummer des Grundstücks
--     ZuhausePos (Vector3)  Punkt vorne am Gartenweg (Ziel der Navigation)
-- Das Grundstück selbst (Zaun, Weg, Stellplatz, Schild) baut Zonen/Glibbwiese.luau.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)

local Zuhause = {}

local STUFE = "HausStufe"
local FARBE = "HausFarbe"
local WARTEN_AUF_SIEDLUNG = 300 -- Sekunden: so lange wird höchstens auf die Glibbwiese gewartet
local GESCHENK_TAG = "GeschenkTag" -- Fortschritt: Tag (seit 1970, UTC) des letzten Tagesgeschenks
local GESCHENK_SERIE = "GeschenkSerie" -- Fortschritt: so viele Tage am Stück abgeholt (1..7)
local STANDARD_GESCHENKE = { 50, 75, 100, 125, 150, 200, 300 }

type Stufe = { name: string, preis: number }

local Glibbwiese: any = nil
local Autohaus: any = nil -- Autohaus.luau, falls vorhanden (Stellplatz)
local besitzer: { [number]: Player } = {} -- Grundstück -> Spieler
local grundstueckVon: { [Player]: number } = {}
local gestartet = false

----------------------------------------------------------------------
-- Werte
----------------------------------------------------------------------

local STANDARD_STUFEN: { Stufe } = {
	{ name = "Hütte", preis = 0 },
	{ name = "Häuschen", preis = 1500 },
	{ name = "Villa", preis = 6000 },
}

local function stufen(): { Stufe }
	local c = (Config :: any).Zuhause
	local s = if type(c) == "table" then c.Stufen else nil
	if type(s) ~= "table" or #s == 0 then
		return STANDARD_STUFEN
	end
	return s
end

local function hausFarben(): { Color3 }
	local f = (Config :: any).HausFarben
	return if type(f) == "table" and #f > 0 then f else { Color3.fromRGB(181, 234, 215) }
end

local function dachFarbe(nr: number): Color3
	local d = (Config :: any).DachFarben
	if type(d) == "table" and #d > 0 then
		return d[(nr - 1) % #d + 1]
	end
	return Color3.fromRGB(214, 96, 86)
end

-- Gespeicherte Stufe (1..#stufen) und Farbe (1..#farben) eines Spielers
local function stufeVon(player: Player): number
	return math.clamp(PlayerData.getFortschritt(player, STUFE), 1, #stufen())
end

local function farbeVon(player: Player): number
	local n = PlayerData.getFortschritt(player, FARBE)
	if n < 1 then
		-- Startfarbe je nach Spieler verschieden (aber immer dieselbe für denselben Spieler)
		n = player.UserId % #hausFarben() + 1
	end
	return (n - 1) % #hausFarben() + 1
end

local function tausender(n: number): string
	local s = tostring(math.floor(n))
	local mit = s:reverse():gsub("(%d%d%d)", "%1."):reverse()
	return (mit:gsub("^%.", ""))
end

----------------------------------------------------------------------
-- Haus bauen (lokal: Mitte der Grundfläche, Vorderseite zeigt nach -Z zur Straße)
----------------------------------------------------------------------

type Bau = { cf: CFrame, m: Model }

local function teil(
	b: Bau,
	klasse: string,
	x: number,
	y: number,
	z: number,
	groesse: Vector3,
	farbe: Color3,
	props: { [string]: any }?
): BasePart
	local p = Instance.new(klasse) :: BasePart
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	p.Color = farbe
	p.Size = groesse
	p.CFrame = b.cf * CFrame.new(x, y + groesse.Y / 2, z)
	if props then
		for k, v in props do
			(p :: any)[k] = v
		end
	end
	p.Parent = b.m
	return p
end

local WEISS = Color3.fromRGB(255, 255, 255)
local GLAS = Color3.fromRGB(170, 214, 255)
local HOLZ = Color3.fromRGB(176, 124, 88)
local BLUMEN = { Color3.fromRGB(255, 120, 170), Color3.fromRGB(255, 214, 90), Color3.fromRGB(190, 140, 255) }

local function fenster(b: Bau, x: number, y: number, z: number, breite: number, hoehe: number)
	teil(b, "Part", x, y - 0.2, z - 0.05, Vector3.new(breite + 0.5, hoehe + 0.5, 0.3), WEISS)
	teil(
		b,
		"Part",
		x,
		y,
		z - 0.2,
		Vector3.new(breite, hoehe, 0.2),
		GLAS,
		{ Material = Enum.Material.Glass, Transparency = 0.25 }
	)
	teil(b, "Part", x, y, z - 0.25, Vector3.new(0.18, hoehe, 0.2), WEISS) -- Sprosse
end

local function blumenkasten(b: Bau, x: number, y: number, z: number, breite: number)
	teil(b, "Part", x, y, z - 0.5, Vector3.new(breite, 0.6, 0.8), HOLZ, { Material = Enum.Material.Wood })
	local n = math.max(2, math.floor(breite / 0.9))
	for i = 1, n do
		local bx = x - breite / 2 + (i - 0.5) * breite / n
		teil(
			b,
			"Part",
			bx,
			y + 0.6,
			z - 0.5,
			Vector3.new(0.6, 0.6, 0.6),
			BLUMEN[i % #BLUMEN + 1],
			{ Shape = Enum.PartType.Ball }
		)
	end
end

-- Satteldach aus zwei Keilen: First parallel zur Vorderseite, Traufe vorne und hinten
local function satteldach(b: Bau, y: number, breite: number, tiefe: number, hoehe: number, farbe: Color3)
	local vorne = Instance.new("WedgePart")
	vorne.Anchored = true
	vorne.Material = Enum.Material.SmoothPlastic
	vorne.Color = farbe
	vorne.Size = Vector3.new(breite, hoehe, tiefe / 2)
	vorne.CFrame = b.cf * CFrame.new(0, y + hoehe / 2, -tiefe / 4)
	vorne.Parent = b.m
	local hinten = vorne:Clone()
	hinten.CFrame = b.cf * CFrame.new(0, y + hoehe / 2, tiefe / 4) * CFrame.Angles(0, math.pi, 0)
	hinten.Parent = b.m
end

local WAND_D = 0.6 -- Wanddicke
local TUER_B, TUER_H = 5, 7.5 -- Türöffnung: ein Glibb (gut 4 breit, knapp 5 hoch) geht bequem hindurch
local DIELE = Color3.fromRGB(214, 170, 120)
local DECKE = Color3.fromRGB(255, 250, 240)

-- Hohles Haus: Holzboden, vier Wände mit Türöffnung vorne bei x = tuerX, Decke auf Höhe hoehe.
-- Innen ist es frei begehbar; Fenster setzen fenster()/innenFenster() auf die Wände.
local function huelle(b: Bau, breite: number, tiefe: number, hoehe: number, wand: Color3, tuerX: number)
	local D = WAND_D
	local vorne = -tiefe / 2 + D / 2
	-- Boden
	teil(
		b,
		"Part",
		0,
		0,
		0,
		Vector3.new(breite - 0.2, 0.3, tiefe - 0.2),
		DIELE,
		{ Name = "Boden", Material = Enum.Material.WoodPlanks }
	)
	-- Rückwand und Seitenwände
	teil(b, "Part", 0, 0, tiefe / 2 - D / 2, Vector3.new(breite, hoehe, D), wand, { Name = "Wand" })
	for _, seite in { -1, 1 } do
		teil(
			b,
			"Part",
			seite * (breite / 2 - D / 2),
			0,
			0,
			Vector3.new(D, hoehe, tiefe - 2 * D),
			wand,
			{ Name = "Wand" }
		)
	end
	-- Vorderwand links und rechts der Tür, darüber der Sturz
	local links0, links1 = -breite / 2, tuerX - TUER_B / 2
	local rechts0, rechts1 = tuerX + TUER_B / 2, breite / 2
	teil(b, "Part", (links0 + links1) / 2, 0, vorne, Vector3.new(links1 - links0, hoehe, D), wand, { Name = "Wand" })
	teil(
		b,
		"Part",
		(rechts0 + rechts1) / 2,
		0,
		vorne,
		Vector3.new(rechts1 - rechts0, hoehe, D),
		wand,
		{ Name = "Wand" }
	)
	teil(b, "Part", tuerX, TUER_H, vorne, Vector3.new(TUER_B, hoehe - TUER_H, D), wand, { Name = "Wand" })
	-- Decke (innen hell)
	teil(b, "Part", 0, hoehe - 0.4, 0, Vector3.new(breite - 0.1, 0.4, tiefe - 0.1), DECKE, { Name = "Decke" })
end

-- Fensterscheibe zusätzlich auf der Innenseite der Vorderwand (außen setzt fenster() Rahmen und Glas)
local function innenFenster(b: Bau, x: number, y: number, tiefe: number, breite: number, hoehe: number)
	local z = -tiefe / 2 + WAND_D + 0.06
	teil(b, "Part", x, y - 0.2, z, Vector3.new(breite + 0.5, hoehe + 0.5, 0.1), WEISS, { CanCollide = false })
	teil(
		b,
		"Part",
		x,
		y,
		z + 0.06,
		Vector3.new(breite, hoehe, 0.05),
		GLAS,
		{ Material = Enum.Material.Glass, Transparency = 0.25, CanCollide = false }
	)
end

local function fensterBeide(b: Bau, x: number, y: number, tiefe: number, breite: number, hoehe: number)
	fenster(b, x, y, -tiefe / 2, breite, hoehe)
	innenFenster(b, x, y, tiefe, breite, hoehe)
end

-- Türrahmen, offene Tür (nach innen geklappt), Stufe und ein Stück Weg bis zum Gartenweg.
-- Liefert das Teil für die Prompts (unsichtbar in der Türöffnung).
local function tuer(b: Bau, x: number, tiefe: number): BasePart
	local z = -tiefe / 2
	-- Rahmen
	for _, seite in { -1, 1 } do
		teil(b, "Part", x + seite * (TUER_B / 2 + 0.2), 0, z - 0.1, Vector3.new(0.4, TUER_H + 0.4, 0.4), WEISS)
	end
	teil(b, "Part", x, TUER_H, z - 0.1, Vector3.new(TUER_B + 0.8, 0.4, 0.4), WEISS)
	-- offene Tür: am linken Rand angeschlagen, nach innen geklappt
	local blatt = Instance.new("Part")
	blatt.Name = "Haustuer"
	blatt.Anchored = true
	blatt.CanCollide = false
	blatt.Material = Enum.Material.Wood
	blatt.Color = HOLZ
	blatt.Size = Vector3.new(TUER_B - 0.2, TUER_H - 0.1, 0.25)
	blatt.CFrame = b.cf
		* CFrame.new(x - TUER_B / 2 + 0.1, 0.3 + blatt.Size.Y / 2, z + WAND_D + 0.15)
		* CFrame.Angles(0, -math.rad(100), 0)
		* CFrame.new(blatt.Size.X / 2, 0, 0)
	blatt.Parent = b.m
	local knauf = Instance.new("Part")
	knauf.Name = "Knauf"
	knauf.Anchored = true
	knauf.CanCollide = false
	knauf.Shape = Enum.PartType.Ball
	knauf.Color = Color3.fromRGB(255, 214, 90)
	knauf.Size = Vector3.new(0.4, 0.4, 0.4)
	knauf.CFrame = blatt.CFrame * CFrame.new(blatt.Size.X / 2 - 0.5, -0.4, -0.25)
	knauf.Parent = b.m
	-- Stufe vor der Tür und Weg bis zum Gartenweg (der endet 10 Studs vor der Hausmitte)
	teil(b, "Part", x, -0.2, z - 1, Vector3.new(TUER_B + 1.2, 0.45, 1.6), Color3.fromRGB(226, 214, 196))
	local wegVon = -(Glibbwiese.HAUS_Z - 17.5)
	if z - 1.8 > wegVon then
		teil(
			b,
			"Part",
			x,
			-0.25,
			(wegVon + z - 1.8) / 2,
			Vector3.new(3, 0.2, z - 1.8 - wegVon),
			Color3.fromRGB(200, 196, 190),
			{ Name = "Hausweg", Material = Enum.Material.Cobblestone, CanCollide = false }
		)
	end
	-- Prompt-Träger in der Türöffnung
	return teil(
		b,
		"Part",
		x,
		2,
		z + 0.3,
		Vector3.new(TUER_B - 0.4, 3, 0.4),
		WEISS,
		{ Name = "TuerPrompts", Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false }
	)
end

----------------------------------------------------------------------
-- Einrichtung (lokal wie das Haus, y = 0.3 ist die Oberkante des Holzbodens)
----------------------------------------------------------------------

local BODEN_Y = 0.3

local function bett(b: Bau, x: number, z: number, decke: Color3)
	teil(b, "Part", x, BODEN_Y, z, Vector3.new(4.4, 1.4, 6.8), HOLZ, { Name = "Bett", Material = Enum.Material.Wood })
	teil(b, "Part", x, BODEN_Y + 1.4, z, Vector3.new(4.1, 0.5, 6.5), WEISS, { Name = "Matratze" })
	teil(b, "Part", x, BODEN_Y + 1.9, z - 0.8, Vector3.new(4.2, 0.35, 4.6), decke, { Name = "Bettdecke" })
	teil(b, "Part", x, BODEN_Y + 1.9, z + 2.4, Vector3.new(3, 0.7, 1.3), WEISS, { Name = "Kissen" })
	teil(b, "Part", x, BODEN_Y, z + 3.2, Vector3.new(4.4, 3.4, 0.4), HOLZ, { Material = Enum.Material.Wood })
end

local function tisch(b: Bau, x: number, z: number, stuehle: number, versatz: number?)
	teil(b, "Part", x, BODEN_Y, z, Vector3.new(0.6, 2.6, 0.6), HOLZ)
	local platte = teil(
		b,
		"Part",
		x,
		BODEN_Y + 2.6,
		z,
		Vector3.new(0.3, 3.6, 3.6),
		HOLZ,
		{ Name = "Tisch", Shape = Enum.PartType.Cylinder, Material = Enum.Material.Wood }
	)
	platte.CFrame = b.cf * CFrame.new(x, BODEN_Y + 2.75, z) * CFrame.Angles(0, 0, math.rad(90))
	for i = 1, stuehle do
		local w = (i - 0.5) / stuehle * math.pi * 2 + (versatz or 0)
		local sx, sz = x + math.cos(w) * 2.4, z + math.sin(w) * 2.4
		local hocker = teil(
			b,
			"Part",
			sx,
			BODEN_Y,
			sz,
			Vector3.new(1.6, 1.4, 1.4),
			BLUMEN[i % #BLUMEN + 1],
			{ Name = "Hocker", Shape = Enum.PartType.Cylinder }
		)
		hocker.CFrame = b.cf * CFrame.new(sx, BODEN_Y + 0.8, sz) * CFrame.Angles(0, 0, math.rad(90))
	end
end

local function teppich(b: Bau, x: number, z: number, breite: number, tiefe: number, farbe: Color3)
	teil(
		b,
		"Part",
		x,
		BODEN_Y,
		z,
		Vector3.new(breite, 0.08, tiefe),
		farbe,
		{ Name = "Teppich", Material = Enum.Material.Fabric, CanCollide = false }
	)
end

local function pflanze(b: Bau, x: number, z: number)
	teil(b, "Part", x, BODEN_Y, z, Vector3.new(1.4, 1.4, 1.4), Color3.fromRGB(214, 120, 90), { Name = "Topf" })
	teil(
		b,
		"Part",
		x,
		BODEN_Y + 1.2,
		z,
		Vector3.new(2.4, 2.4, 2.4),
		Color3.fromRGB(110, 196, 120),
		{ Name = "Pflanze", Shape = Enum.PartType.Ball }
	)
end

local function regal(b: Bau, x: number, z: number, drehung: number)
	local m = b.cf * CFrame.new(x, 0, z) * CFrame.Angles(0, drehung, 0)
	local unter: Bau = { cf = m, m = b.m }
	teil(unter, "Part", 0, BODEN_Y, 0, Vector3.new(4, 5, 1.2), HOLZ, { Name = "Regal", Material = Enum.Material.Wood })
	for i, y in { 1.2, 2.6, 4 } do
		for k = 1, 3 do
			teil(
				unter,
				"Part",
				-1.2 + (k - 1) * 1.2 + (i % 2) * 0.2,
				BODEN_Y + y - 1.1,
				-0.4,
				Vector3.new(0.5, 1, 0.5),
				BLUMEN[(i + k) % #BLUMEN + 1],
				{ Name = "Buch", CanCollide = false }
			)
		end
	end
end

local function sofa(b: Bau, x: number, z: number, farbe: Color3)
	teil(b, "Part", x, BODEN_Y, z, Vector3.new(6, 1.4, 2.6), farbe, { Name = "Sofa", Material = Enum.Material.Fabric })
	teil(b, "Part", x, BODEN_Y, z + 1.1, Vector3.new(6, 3, 0.8), farbe, { Material = Enum.Material.Fabric })
	for _, s in { -1, 1 } do
		teil(b, "Part", x + s * 2.8, BODEN_Y, z, Vector3.new(0.8, 2.2, 2.6), farbe, { Material = Enum.Material.Fabric })
	end
end

-- Hängelampe unter der Decke: leuchtender Gelee-Tropfen mit warmem Licht
local function lampe(b: Bau, x: number, z: number, hoehe: number)
	teil(b, "Part", x, hoehe - 2, z, Vector3.new(0.15, 1.8, 0.15), WEISS, { CanCollide = false })
	local kugel = teil(
		b,
		"Part",
		x,
		hoehe - 3,
		z,
		Vector3.new(1.4, 1.4, 1.4),
		Color3.fromRGB(255, 232, 170),
		{ Name = "Lampe", Shape = Enum.PartType.Ball, Material = Enum.Material.Neon, CanCollide = false }
	)
	local licht = Instance.new("PointLight")
	licht.Color = Color3.fromRGB(255, 226, 180)
	licht.Range = 16
	licht.Brightness = 0.9
	licht.Shadows = false
	licht.Parent = kugel
end

-- Tür genau am Ende des Gartenwegs (Grundstück x = -3,5), in Haus-Koordinaten
local function tuerX(): number
	return -3.5 - Glibbwiese.HAUS_X
end

local function huette(b: Bau, wand: Color3, dach: Color3): BasePart
	local TUER_X = tuerX()
	local B, H, T = 15, 10, 14
	huelle(b, B, T, H, wand, TUER_X)
	teil(b, "Part", 0, H - 0.4, 0, Vector3.new(B + 0.6, 0.6, T + 0.6), WEISS) -- Traufkante
	satteldach(b, H, B + 1.4, T + 2, 4.5, dach)
	teil(b, "Part", 3.5, H + 2, 3, Vector3.new(1.4, 4, 1.4), Color3.fromRGB(200, 120, 110), { Name = "Schornstein" })
	fensterBeide(b, 3.6, 3.4, T, 3, 3)
	blumenkasten(b, 3.6, 2.6, -T / 2, 3.4)
	-- Einrichtung: Bett, Tisch mit zwei Hockern, Teppich, Pflanze, Lampe
	bett(b, 4.2, 2.9, BLUMEN[1])
	tisch(b, -3.8, 3.6, 2, -math.pi / 2) -- Hocker links und rechts vom Tisch
	teppich(b, -0.5, -1.5, 6, 4, Color3.fromRGB(255, 196, 120))
	pflanze(b, 5.4, -4.4)
	lampe(b, 0, 0.5, H)
	return tuer(b, TUER_X, T)
end

local function haeuschen(b: Bau, wand: Color3, dach: Color3): BasePart
	local TUER_X = tuerX()
	local B, H, T = 18, 11, 15
	huelle(b, B, T, H, wand, TUER_X)
	teil(b, "Part", 0, H - 0.4, 0, Vector3.new(B + 0.6, 0.6, T + 0.6), WEISS) -- Traufkante
	satteldach(b, H, B + 1.4, T + 2, 5.5, dach)
	teil(b, "Part", 5, H + 2.5, 3, Vector3.new(1.6, 4.5, 1.6), Color3.fromRGB(200, 120, 110), { Name = "Schornstein" })
	for _, x in { -7.1, 4.6 } do
		fensterBeide(b, x, 3.6, T, 2.6, 3.2)
		blumenkasten(b, x, 2.8, -T / 2, 3)
	end
	-- Veranda: Boden, zwei Pfosten, Vordach über der Tür
	teil(b, "Part", TUER_X, -0.1, -T / 2 - 1.8, Vector3.new(8, 0.5, 3.4), HOLZ, { Material = Enum.Material.WoodPlanks })
	for _, s in { -1, 1 } do
		teil(b, "Part", TUER_X + s * 3.7, 0.4, -T / 2 - 3.2, Vector3.new(0.5, 8, 0.5), WEISS)
	end
	teil(b, "Part", TUER_X, 8.4, -T / 2 - 1.8, Vector3.new(8.6, 0.5, 3.8), dach)
	-- Einrichtung: Schlafecke, Esstisch, Sofa mit Teppich, Bücherregal
	bett(b, 5.6, 3.6, BLUMEN[3])
	tisch(b, 4.5, -3.2, 3)
	sofa(b, -4, 5.3, Color3.fromRGB(140, 200, 255))
	teppich(b, -2.5, 1, 8, 5, Color3.fromRGB(255, 186, 210))
	regal(b, -7.7, -3.5, math.rad(-90))
	lampe(b, 0, 0, H)
	return tuer(b, TUER_X, T)
end

local function villa(b: Bau, wand: Color3, dach: Color3): BasePart
	local TUER_X = tuerX()
	local B, H1, H2, T = 20, 11, 8, 17
	huelle(b, B, T, H1, wand, TUER_X)
	teil(b, "Part", 0, H1 - 0.3, 0, Vector3.new(B + 0.6, 0.6, T + 0.6), WEISS) -- Gesims
	-- Obergeschoss (von außen; innen ist das Erdgeschoss ein großer, hoher Raum)
	teil(b, "Part", 0, H1 + 0.3, 0, Vector3.new(B, H2, T), wand, { Name = "Wand" })
	teil(b, "Part", 0, H1 + H2, 0, Vector3.new(B + 0.6, 0.6, T + 0.6), WEISS) -- Traufkante
	satteldach(b, H1 + H2 + 0.3, B + 1.6, T + 2, 6, dach)
	-- Turm vorne rechts: Zylinder mit Kuppel (wackeliger Gelee-Turm)
	local tx, tz = B / 2 - 2.5, -T / 2 - 0.5
	local turm = teil(
		b,
		"Part",
		tx,
		0,
		tz,
		Vector3.new(H1 + H2 + 3, 5.4, 5.4),
		wand,
		{ Shape = Enum.PartType.Cylinder, Name = "Wand" }
	)
	turm.CFrame = b.cf * CFrame.new(tx, (H1 + H2 + 3) / 2, tz) * CFrame.Angles(0, 0, math.rad(90))
	local kuppel = teil(
		b,
		"Part",
		tx,
		H1 + H2 + 0.4,
		tz,
		Vector3.new(6.4, 6.4, 6.4),
		dach,
		{ Shape = Enum.PartType.Ball, Name = "Kuppel" }
	)
	kuppel.CFrame = b.cf * CFrame.new(tx, H1 + H2 + 3, tz)
	teil(
		b,
		"Part",
		tx,
		H1 + H2 + 6,
		tz,
		Vector3.new(0.9, 0.9, 0.9),
		Color3.fromRGB(255, 214, 90),
		{ Shape = Enum.PartType.Ball }
	)
	-- Fenster unten (innen und außen) und oben
	fensterBeide(b, -7.2, 3.6, T, 3, 3.6)
	blumenkasten(b, -7.2, 2.8, -T / 2, 3.4)
	for _, x in { -7.2, TUER_X } do
		fenster(b, x, H1 + 2.4, -T / 2, 3.2, 3.2)
	end
	-- Balkon über der Tür
	teil(b, "Part", TUER_X, H1 + 0.2, -T / 2 - 1.3, Vector3.new(7, 0.5, 2.6), WEISS)
	teil(b, "Part", TUER_X, H1 + 0.7, -T / 2 - 2.5, Vector3.new(7, 1.4, 0.25), WEISS, { Transparency = 0.1 })
	-- Einrichtung: großes Bett, Esstisch für vier, Sofa-Ecke, zwei Regale, Pflanzen, zwei Lampen
	bett(b, 6.6, 4.6, BLUMEN[2])
	tisch(b, -5.8, 4, 4)
	sofa(b, 0.8, 6.4, Color3.fromRGB(190, 140, 255))
	teppich(b, 0.6, 2, 9, 6, Color3.fromRGB(150, 220, 200))
	regal(b, -8.7, -3, math.rad(-90))
	regal(b, 8.7, -2.5, math.rad(90))
	pflanze(b, -8.2, -6.6)
	pflanze(b, 4.6, -6.4)
	lampe(b, -4, 0, H1)
	lampe(b, 4, 0, H1)
	return tuer(b, TUER_X, T)
end

local BAUER = { huette, haeuschen, villa }

----------------------------------------------------------------------
-- Grundstück vergeben, Haus setzen, Prompts
----------------------------------------------------------------------

local function schildSetzen(nr: number, text: string)
	local m = Glibbwiese and Glibbwiese.modell(nr)
	local schild = m and m:FindFirstChild("Namensschild")
	local gui = schild and schild:FindFirstChild("Text")
	local label = gui and gui:FindFirstChild("Name")
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

local function hausWeg(nr: number)
	local m = Glibbwiese and Glibbwiese.modell(nr)
	local haus = m and m:FindFirstChild("Haus")
	if haus then
		haus:Destroy()
	end
end

----------------------------------------------------------------------
-- Tagesgeschenk im eigenen Briefkasten (Config.Tagesgeschenk): jeden Tag einmal, mit Serie bis 7 Tage
----------------------------------------------------------------------

local function heute(): number
	return math.floor(os.time() / 86400)
end

local function geschenke(): { number }
	local c = (Config :: any).Tagesgeschenk
	local p = if type(c) == "table" then c.Perlen else nil
	return if type(p) == "table" and #p > 0 then p else STANDARD_GESCHENKE
end

local function geschenkDa(player: Player): boolean
	return PlayerData.getFortschritt(player, GESCHENK_TAG) < heute()
end

-- Welcher Serientag wäre das heutige Geschenk? (gestern abgeholt: einer mehr, sonst wieder 1)
local function serieHeute(player: Player): number
	local letzter = PlayerData.getFortschritt(player, GESCHENK_TAG)
	local serie = PlayerData.getFortschritt(player, GESCHENK_SERIE)
	if letzter == heute() - 1 and serie >= 1 then
		return serie % #geschenke() + 1
	end
	return 1
end

-- Fahne am Briefkasten hoch (Geschenk wartet) oder unten, Prompt an oder aus
local function briefkastenZeigen(player: Player)
	local nr = grundstueckVon[player]
	local m = nr and Glibbwiese and Glibbwiese.modell(nr)
	local kasten = m and m:FindFirstChild("Briefkasten")
	if not kasten then
		return
	end
	local da = geschenkDa(player)
	local fahne = m:FindFirstChild("Fahne")
	if fahne and fahne:IsA("BasePart") then
		fahne.Transparency = if da then 0 else 1
	end
	local p = kasten:FindFirstChild("Tagesgeschenk")
	if p and p:IsA("ProximityPrompt") then
		p.Enabled = da
		p.ObjectText = "Tag " .. serieHeute(player) .. " · " .. geschenke()[serieHeute(player)] .. " Perlen"
	end
end

local function geschenkAbholen(player: Player)
	if not geschenkDa(player) then
		Jobs.meldung(player, "Heute warst du schon am Briefkasten. Morgen gibt es das nächste Geschenk!")
		return
	end
	local serie = serieHeute(player)
	local perlen = geschenke()[serie]
	PlayerData.setFortschritt(player, GESCHENK_TAG, heute())
	PlayerData.setFortschritt(player, GESCHENK_SERIE, serie)
	PlayerData.addPerlen(player, perlen)
	local naechstes = geschenke()[serie % #geschenke() + 1]
	Jobs.meldung(
		player,
		"📬 Tagesgeschenk Tag " .. serie .. ": +" .. perlen .. " Perlen! Morgen wieder: " .. naechstes .. " Perlen."
	)
	Jobs.klang(player, "Bonus")
	briefkastenZeigen(player)
	PlayerData.speichernJetzt(player)
end

local function briefkastenVorbereiten(player: Player)
	local nr = grundstueckVon[player]
	local m = nr and Glibbwiese and Glibbwiese.modell(nr)
	local kasten = m and m:FindFirstChild("Briefkasten")
	if not kasten or not kasten:IsA("BasePart") then
		return
	end
	local alt = kasten:FindFirstChild("Tagesgeschenk")
	if alt then
		alt:Destroy()
	end
	local p = Instance.new("ProximityPrompt")
	p.Name = "Tagesgeschenk"
	p.ActionText = "Tagesgeschenk"
	p.HoldDuration = 0
	p.MaxActivationDistance = 9
	p.RequiresLineOfSight = false
	p.Parent = kasten
	Jobs.besitzerPrompt(p, player)
	p.Triggered:Connect(function(wer)
		if wer == player then
			geschenkAbholen(player)
		end
	end)
	briefkastenZeigen(player)
	if geschenkDa(player) then
		-- leicht versetzt, damit nicht alle Spieler eines frischen Servers im selben Moment benachrichtigt werden
		task.delay(6 + math.random() * 4, function()
			if grundstueckVon[player] and geschenkDa(player) then
				Jobs.meldung(player, "📬 In deinem Briefkasten in der Glibbwiese wartet ein Geschenk!")
			end
		end)
	end
end

local function briefkastenLeeren(nr: number)
	local m = Glibbwiese and Glibbwiese.modell(nr)
	local kasten = m and m:FindFirstChild("Briefkasten")
	local p = kasten and kasten:FindFirstChild("Tagesgeschenk")
	if p then
		p:Destroy()
	end
	local fahne = m and m:FindFirstChild("Fahne")
	if fahne and fahne:IsA("BasePart") then
		fahne.Transparency = 1
	end
end

-- Stellplatz vor dem Haus: Platz fürs eigene Auto (Autohaus.luau holt es dorthin)
local function stellplatzCFrame(player: Player): CFrame?
	local nr = grundstueckVon[player]
	local gs = nr and Glibbwiese and Glibbwiese.grundstuecke()[nr]
	if not gs then
		return nil
	end
	return gs.cf * CFrame.new(Glibbwiese.STELLPLATZ.X, 0, Glibbwiese.STELLPLATZ.Z)
end

-- Welches Auto kommt auf den Stellplatz? Das zuletzt geholte, sonst das erste gekaufte.
local function lieblingsAuto(player: Player): string?
	local aktiv = player:GetAttribute("AutoAktiv")
	if type(aktiv) == "string" then
		return aktiv
	end
	local holen = (PlayerData :: any).getFahrzeuge
	local ok, liste = pcall(function()
		return if type(holen) == "function" then holen(player) else {}
	end)
	return if ok and type(liste) == "table" and type(liste[1]) == "string" then liste[1] else nil
end

local function stellplatzVorbereiten(player: Player)
	local nr = grundstueckVon[player]
	local m = nr and Glibbwiese and Glibbwiese.modell(nr)
	local platz = m and m:FindFirstChild("Stellplatz")
	if not platz or not platz:IsA("BasePart") or not Autohaus then
		return
	end
	local alt = platz:FindFirstChild("AutoHolen")
	if alt then
		alt:Destroy()
	end
	local p = Instance.new("ProximityPrompt")
	p.Name = "AutoHolen"
	p.ActionText = "🚗 Auto holen"
	p.ObjectText = "Mein Stellplatz"
	p.KeyboardKeyCode = Enum.KeyCode.G -- E steigt in ein Auto ein, R ist Umplumpsen
	p.HoldDuration = 0
	p.MaxActivationDistance = 10
	p.RequiresLineOfSight = false
	p.Parent = platz
	Jobs.besitzerPrompt(p, player)
	p.Triggered:Connect(function(wer)
		if wer ~= player then
			return
		end
		local id = lieblingsAuto(player)
		if not id then
			Jobs.meldung(player, "Du hast noch kein Auto. Im Autohaus in der Stadt gibt es welche!")
			Jobs.klang(player, "Nein")
			return
		end
		Autohaus.holen(player, id)
	end)
end

local function stellplatzLeeren(nr: number)
	local m = Glibbwiese and Glibbwiese.modell(nr)
	local platz = m and m:FindFirstChild("Stellplatz")
	local p = platz and platz:FindFirstChild("AutoHolen")
	if p then
		p:Destroy()
	end
end

local hausSetzen -- unten

local function ausbauen(player: Player)
	local nr = grundstueckVon[player]
	if not nr then
		return
	end
	local jetzt = stufeVon(player)
	local naechste = stufen()[jetzt + 1]
	if not naechste then
		Jobs.meldung(player, "Dein Haus ist schon fertig ausgebaut!")
		return
	end
	if not PlayerData.ausgeben(player, naechste.preis) then
		Jobs.meldung(
			player,
			"Dir fehlen noch Perlen: " .. naechste.name .. " kostet " .. tausender(naechste.preis) .. "."
		)
		Jobs.klang(player, "Nein")
		return
	end
	PlayerData.setFortschritt(player, STUFE, jetzt + 1)
	hausSetzen(player, true)
	Jobs.meldung(player, "Hurra! Dein " .. naechste.name .. " steht!")
	Jobs.klang(player, "Gekauft")
	PlayerData.speichernJetzt(player)
end

local function farbeWechseln(player: Player)
	if not grundstueckVon[player] then
		return
	end
	PlayerData.setFortschritt(player, FARBE, farbeVon(player) % #hausFarben() + 1)
	hausSetzen(player, false)
	Jobs.klang(player, "Plopp")
end

local function prompt(
	teilchen: BasePart,
	player: Player,
	aktion: string,
	objekt: string,
	taste: Enum.KeyCode,
	fn: (Player) -> ()
)
	local p = Instance.new("ProximityPrompt")
	p.Name = aktion
	p.ActionText = aktion
	p.ObjectText = objekt
	p.KeyboardKeyCode = taste
	p.HoldDuration = 0
	p.MaxActivationDistance = 10
	p.RequiresLineOfSight = false
	p.Parent = teilchen
	Jobs.besitzerPrompt(p, player)
	p.Triggered:Connect(function(wer)
		if wer == player then
			fn(player)
		end
	end)
end

hausSetzen = function(player: Player, mitEffekt: boolean)
	local nr = grundstueckVon[player]
	local m = nr and Glibbwiese and Glibbwiese.modell(nr)
	if not m then
		return
	end
	hausWeg(nr)
	local gs = Glibbwiese.grundstuecke()[nr]
	local stufe = stufeVon(player)
	local farbNr = farbeVon(player)
	local haus = Instance.new("Model")
	haus.Name = "Haus"
	haus:SetAttribute("Stufe", stufe)
	local b: Bau = { cf = gs.cf * CFrame.new(Glibbwiese.HAUS_X, 0, Glibbwiese.HAUS_Z), m = haus }
	local tuerTeil = BAUER[math.clamp(stufe, 1, #BAUER)](b, hausFarben()[farbNr], dachFarbe(farbNr))

	local naechste = stufen()[stufe + 1]
	if naechste then
		prompt(
			tuerTeil,
			player,
			"Ausbauen",
			naechste.name .. " · " .. tausender(naechste.preis) .. " Perlen",
			Enum.KeyCode.E,
			ausbauen
		)
	end
	prompt(tuerTeil, player, "Farbe", "Hausfarbe wechseln", Enum.KeyCode.F, farbeWechseln)
	haus.Parent = m

	if mitEffekt then
		-- kleiner Gelee-Hüpfer: das neue Haus wächst aus dem Boden
		for _, t in haus:GetDescendants() do
			if t:IsA("BasePart") then
				local ziel = t.CFrame
				t.CFrame = ziel * CFrame.new(0, -3, 0)
				TweenService:Create(t, TweenInfo.new(0.6, Enum.EasingStyle.Back), { CFrame = ziel }):Play()
			end
		end
	end
end

-- Auf bewohnten Grundstücken kurzer Rasen statt hohem Gras (Glibbwiese.rasen)
local function rasenMaehen(nr: number, an: boolean)
	local ok, fehler = pcall(function()
		if Glibbwiese and Glibbwiese.rasen then
			local zellen = Glibbwiese.rasen(nr, an)
			print(
				string.format(
					"[Zuhause] Grundstück %d: %d Zellen %s",
					nr,
					zellen,
					if an then "gemäht" else "Gras zurück"
				)
			)
		end
	end)
	if not ok then
		warn("[Zuhause] Rasen " .. nr .. ": " .. tostring(fehler))
	end
end

local function vergeben(player: Player)
	if grundstueckVon[player] or player.Parent ~= Players or not Glibbwiese then
		return
	end
	local liste = Glibbwiese.grundstuecke()
	for _, gs in liste do
		if not besitzer[gs.nr] and Glibbwiese.modell(gs.nr) then
			besitzer[gs.nr] = player
			grundstueckVon[player] = gs.nr
			schildSetzen(gs.nr, player.DisplayName)
			player:SetAttribute("ZuhauseNr", gs.nr)
			player:SetAttribute("ZuhausePos", (gs.cf * CFrame.new(-3.5, 0, -2)).Position)
			hausSetzen(player, false)
			rasenMaehen(gs.nr, true)
			briefkastenVorbereiten(player)
			stellplatzVorbereiten(player)
			return
		end
	end
	Jobs.meldung(player, "Die Glibbwiese ist gerade voll. Sobald ein Grundstück frei wird, bekommst du eins!")
end

local function freigeben(player: Player)
	local nr = grundstueckVon[player]
	grundstueckVon[player] = nil
	if not nr then
		return
	end
	besitzer[nr] = nil
	hausWeg(nr)
	rasenMaehen(nr, false)
	briefkastenLeeren(nr)
	stellplatzLeeren(nr)
	schildSetzen(nr, "Frei")
	-- Wartet jemand ohne Grundstück? Der bekommt dieses.
	for _, p in Players:GetPlayers() do
		if not grundstueckVon[p] and PlayerData.get(p) then
			vergeben(p)
			break
		end
	end
end

-- Das Grundstück eines Spielers (oder nil), z. B. für den Stellplatz
function Zuhause.grundstueck(player: Player): any
	local nr = grundstueckVon[player]
	return if nr and Glibbwiese then Glibbwiese.grundstuecke()[nr] else nil
end

function Zuhause.init()
	local c = (Config :: any).Zuhause
	if gestartet or (type(c) == "table" and c.Aktiv == false) then
		return
	end
	gestartet = true
	local modul = script.Parent:FindFirstChild("Zonen")
	modul = modul and modul:FindFirstChild("Glibbwiese")
	if not modul then
		warn("[Zuhause] Zonen/Glibbwiese fehlt")
		return
	end
	Glibbwiese = require(modul :: any)
	-- Autohaus da? Dann kommt ein geholtes Auto am Zuhause auf den Stellplatz.
	local ah = script.Parent:FindFirstChild("Autohaus")
	if ah then
		local ok, m = pcall(require, ah :: any)
		if ok and type(m) == "table" and type(m.holen) == "function" then
			Autohaus = m
			m.stellplatzVon = stellplatzCFrame
		end
	end

	Players.PlayerRemoving:Connect(freigeben)
	task.spawn(function()
		-- Die Glibbwiese entsteht mit dem Festland im Hintergrund
		local bis = os.clock() + WARTEN_AUF_SIEDLUNG
		while not Glibbwiese.modell(1) and os.clock() < bis do
			task.wait(1)
		end
		if not Glibbwiese.modell(1) then
			warn("[Zuhause] Die Glibbwiese wurde nicht gebaut")
			return
		end
		PlayerData.beimLaden(function(player)
			local ok, fehler = pcall(vergeben, player)
			if not ok then
				warn("[Zuhause] " .. tostring(fehler))
			end
		end)
	end)
end

return Zuhause
