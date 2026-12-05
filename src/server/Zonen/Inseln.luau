-- Inseln: die drei kleinen Inseln im Süden (Muschelinsel, Palmeninsel, Schatzinsel).
--
-- Muschelinsel: Holzsteg mit Bootsanleger, Fischerhütte mit Briefkasten 601, Palmen, Riesenmuscheln,
--               Ruderboot.
-- Palmeninsel:  Palmen, Hängematte, Lagerfeuerstelle, Strandbar mit Cocktailkarte (Barkeeper: Cocktailbar.luau),
--               Holzsteg mit Bootsanleger.
-- Schatzinsel:  Schatzkiste mit leuchtenden Perlen, kleiner Leuchtturm, Schiffswrack, Flaschenpost,
--               Holzsteg mit Bootsanleger.
-- An den Bootsanlegern legt das Inselboot an (Lage der Stege: Shared/Inselboot.luau).
--
-- Die Lage der Inseln steht in Weltkarte.Inseln. Wo genau die Küste liegt, wird mit
-- Weltkarte.hoehe gesucht (die Inseln haben eine leicht unregelmäßige Form).
-- Die Bau-Helfer (Palmen, Boote, Briefkasten, ...) kommen aus Perlenbucht.luau.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local InselbootDaten = require(ReplicatedStorage.Shared.Inselboot)
local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)
local Perlenbucht = require(script.Parent.Perlenbucht)

local Inseln = {}

local F = Perlenbucht.Farben
local BUNT = Perlenbucht.Bunt
local BIRNEN = Perlenbucht.Birnen
local DACH = Perlenbucht.Dach
local M = Enum.Material
local boden = Perlenbucht.boden
local bodenSpanne = Perlenbucht.bodenSpanne

local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end

local STEG_Y = 2.6 -- Oberkante der Inselstege

----------------------------------------------------------------------
-- Helfer
----------------------------------------------------------------------

local function inselDaten(id: string)
	for _, insel in Weltkarte.Inseln do
		if insel.id == id then
			return insel
		end
	end
	return nil
end

-- Wie weit ist es von (cx, cz) in Richtung (dx, dz), bis der Boden unter `grenze` fällt?
local function abstandBis(cx: number, cz: number, dx: number, dz: number, grenze: number): number
	for r = 0, 250 do
		if boden(cx + dx * r, cz + dz * r) < grenze then
			return r
		end
	end
	return 250
end

-- Einheitsrichtung zu einem Winkel (0 = Osten, 90° = Süden)
local function richtung(grad: number): (number, number)
	local w = math.rad(grad)
	return math.cos(w), math.sin(w)
end

-- CFrame am Punkt (x, z) auf Höhe y, dessen -Z-Achse in Richtung (dx, dz) zeigt
local function blickCF(x: number, y: number, z: number, dx: number, dz: number): CFrame
	local p = Vector3.new(x, y, z)
	return CFrame.lookAt(p, p + Vector3.new(dx, 0, dz))
end

-- Holzsteg von a nach b (Vector3 mit Y = Oberkante), mit Pfählen bis zum Grund und Geländer
local function steg(B, eltern, a: Vector3, b: Vector3, breite: number, mitGelaender: boolean)
	local d = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
	local laenge = d.Magnitude
	local cf = CFrame.lookAt(a, Vector3.new(b.X, a.Y, b.Z))
	B:teil(
		eltern,
		"Deck",
		"Block",
		Vector3.new(breite, 0.5, laenge),
		cf * CFrame.new(0, -0.25, -laenge / 2),
		F.holzHell,
		M.WoodPlanks,
		true
	)
	for _, s in { -1, 1 } do
		B:teil(
			eltern,
			"Blende",
			"Block",
			Vector3.new(0.3, 0.8, laenge),
			cf * CFrame.new(s * (breite / 2 + 0.15), -0.55, -laenge / 2),
			F.holz,
			M.Wood,
			true
		)
	end
	local n = math.max(1, math.floor(laenge / 8))
	for i = 0, n do
		local p = cf * Vector3.new(0, 0, -laenge * i / n)
		for _, s in { -1, 1 } do
			local q = p + cf.RightVector * s * (breite / 2 - 0.4)
			B:pfahl(eltern, "Pfahl", q.X, q.Z, a.Y - 0.5, 0.9, F.holzDunkel, M.Wood)
		end
	end
	if mitGelaender then
		B.untergrund = a.Y
		for _, s in { -1, 1 } do
			local versatz = cf.RightVector * s * (breite / 2 - 0.25)
			Perlenbucht.gelaender(B, eltern, a + versatz, Vector3.new(b.X, a.Y, b.Z) + versatz, 5, F.weiss)
		end
		B.untergrund = nil
	end
	return cf, laenge
end

-- Holzsteg mit Bootsanleger für das Inselboot (Lage aus Shared/Inselboot.luau, damit das Boot genau dort
-- anlegt). Am Ende liegt quer der Anleger mit Pollern und einer Laterne. Liefert die Steg-Daten.
local function bootssteg(K, eltern, id: string)
	local st = InselbootDaten.steg(id)
	if not st then
		return nil
	end
	local B = K.B
	steg(B, eltern, st.a, st.b, 6, true)
	local cfEnde = st.ende
	B:teil(
		eltern,
		"Anleger",
		"Block",
		Vector3.new(18, 0.5, 6),
		cfEnde * CFrame.new(0, -0.25, -3),
		F.holzHell,
		M.WoodPlanks,
		true
	)
	for _, e in { { -8.4, -0.5 }, { 8.4, -0.5 }, { -8.4, -5.5 }, { 8.4, -5.5 } } do
		local p = cfEnde * Vector3.new(e[1], 0, e[2])
		B:pfahl(eltern, "Pfahl", p.X, p.Z, STEG_Y + 1.4, 1, F.holzDunkel, M.Wood)
		B:teil(
			eltern,
			"Pollerkappe",
			"Ball",
			Vector3.new(1.1, 1.1, 1.1),
			CFrame.new(p + Vector3.new(0, 1.45, 0)),
			F.weiss
		)
	end
	B.untergrund = STEG_Y
	Perlenbucht.laterne(B, eltern, (cfEnde * CFrame.new(-3.5, 0, -5)).Position, F.himmel, false)
	B.untergrund = nil
	-- Steganfang für die Natur sperren
	table.insert(K.erg.Hindernisse, { x = st.a.X, z = st.a.Z, r = 6 })
	return st
end

----------------------------------------------------------------------
-- Muschelinsel
----------------------------------------------------------------------

-- Riesige Schneckenmuschel (Spirale aus kleiner werdenden Kugeln)
local function schnecke(B, eltern, x: number, z: number, drehung: number)
	local y = boden(x, z) - 0.6
	local cf = CFrame.new(x, y, z) * CFrame.Angles(0, drehung, 0)
	for i = 0, 6 do
		local g = 4.2 * (0.8 ^ i)
		local w = i * 1.1
		local p = cf * Vector3.new(math.cos(w) * 1.4 * (0.85 ^ i), g * 0.45 + i * 0.75, math.sin(w) * 1.4 * (0.85 ^ i))
		local farbe = if i % 2 == 0 then F.rosaHell else F.creme
		local teil =
			B:teil(eltern, "Schnecke", "Ball", Vector3.new(g, g, g), CFrame.new(p), farbe, M.SmoothPlastic, i < 2)
		if i == 0 then
			B:imBoden(teil)
		end
	end
end

local function baueMuschelinsel(K)
	local insel = inselDaten("Muschelinsel")
	if not insel then
		return
	end
	local B = K.B
	local ordner = Instance.new("Folder")
	ordner.Name = "Muschelinsel"
	ordner.Parent = K.ordner
	local cx, cz = insel.x, insel.z

	-- Steg nach Nordwesten (Richtung Stadt) mit dem Anleger des Inselboots
	local st = bootssteg(K, ordner, "Muschelinsel")
	if not st then
		return
	end
	local a, b, dx, dz = st.a, st.b, st.dx, st.dz
	local rStart = Vector3.new(a.X - cx, 0, a.Z - cz).Magnitude
	local rEnde = Vector3.new(b.X - cx, 0, b.Z - cz).Magnitude
	-- Ruderboot längs neben dem Steg (vor dem Anleger liegt das Inselboot)
	local bootCF = st.ende * CFrame.new(12.5, 0, 6)
	local bp = bootCF.Position
	Perlenbucht.boot(B, ordner, CFrame.new(bp.X, 0, bp.Z) * bootCF.Rotation, F.mint, "Ruderboot")
	-- Schild am Steganfang
	local schildPos = a + Vector3.new(-dz, 0, dx) * 5
	local sh = boden(schildPos.X, schildPos.Z)
	for _, s in { -1.6, 1.6 } do
		local q = blickCF(schildPos.X, sh, schildPos.Z, dx, dz) * CFrame.new(s, 2, 0)
		B:imBoden(
			B:teil(ordner, "Schildpfosten", "Block", Vector3.new(0.35, 5, 0.35), q * CFrame.new(0, -0.6, 0), F.weiss)
		)
	end
	local schild = B:teil(
		ordner,
		"Inselschild",
		"Block",
		Vector3.new(4.6, 1.8, 0.25),
		blickCF(schildPos.X, sh + 3.6, schildPos.Z, dx, dz),
		F.rosaHell
	)
	B:schrift(schild, "🐚 Muschelinsel", Enum.NormalId.Front, F.dunkel, 40)
	table.insert(K.erg.Hindernisse, { x = schildPos.X, z = schildPos.Z, r = 4 })

	-- Fischerhütte mit Veranda, Tür Richtung Steg
	local hx, hz = cx + dx * 12, cz + dz * 12
	local hutCF = blickCF(hx, 0, hz, dx, dz)
	local tief, hoch = bodenSpanne(hutCF * CFrame.new(0, 0, -1.75), 7.5, 6.8)
	local y = hoch + 0.6
	local huette = Instance.new("Model")
	huette.Name = "Fischerhuette"
	huette.Parent = ordner
	B:imBoden(
		B:teil(
			huette,
			"Sockel",
			"Block",
			Vector3.new(15, y - tief + 1.2, 13.5),
			hutCF * CFrame.new(0, (y + tief - 1.2) / 2, -1.75),
			F.holz,
			M.WoodPlanks,
			true
		)
	)
	local cf = hutCF + Vector3.new(0, y, 0)
	B:teil(huette, "Haus", "Block", Vector3.new(12, 7, 9), cf * CFrame.new(0, 3.5, 0), F.himmel, M.WoodPlanks, true)
	for _, e in { { -6, -4.5 }, { 6, -4.5 }, { -6, 4.5 }, { 6, 4.5 } } do
		B:teil(huette, "Eckleiste", "Block", Vector3.new(0.5, 7, 0.5), cf * CFrame.new(e[1], 3.5, e[2]), F.weiss)
	end
	B:teil(huette, "Tuerrahmen", "Block", Vector3.new(3.2, 5.4, 0.2), cf * CFrame.new(0, 2.7, -4.55), F.weiss)
	B:teil(huette, "Tuer", "Block", Vector3.new(2.6, 5, 0.25), cf * CFrame.new(0, 2.5, -4.6), rgb(236, 120, 150))
	B:teil(huette, "Knauf", "Ball", Vector3.new(0.4, 0.4, 0.4), cf * CFrame.new(0.9, 2.4, -4.8), F.gold)
	for _, sx in { -3.8, 3.8 } do
		B:teil(huette, "Fensterrahmen", "Block", Vector3.new(2.6, 2.4, 0.15), cf * CFrame.new(sx, 4.2, -4.55), F.weiss)
		B:fenster(
			B:teil(
				huette,
				"Fenster",
				"Block",
				Vector3.new(2.1, 1.9, 0.2),
				cf * CFrame.new(sx, 4.2, -4.6),
				F.glas,
				M.Glass
			)
		)
		for _, l in { -1, 1 } do
			B:teil(
				huette,
				"Laden",
				"Block",
				Vector3.new(1, 2.4, 0.2),
				cf * CFrame.new(sx + l * 1.85, 4.2, -4.6),
				F.vanille
			)
		end
		B:teil(
			huette,
			"Blumenkasten",
			"Block",
			Vector3.new(2.4, 0.6, 0.6),
			cf * CFrame.new(sx, 2.8, -4.9),
			F.holz,
			M.Wood
		)
		for k = -1, 1 do
			B:teil(
				huette,
				"Bluete",
				"Ball",
				Vector3.new(0.6, 0.6, 0.6),
				cf * CFrame.new(sx + k * 0.7, 3.25, -4.9),
				BIRNEN[(k + 2) % #BIRNEN + 1]
			)
		end
	end
	for _, sx in { -1, 1 } do
		B:fenster(
			B:teil(
				huette,
				"Bullauge",
				"Zylinder",
				Vector3.new(0.3, 1.8, 1.8),
				cf * CFrame.new(sx * 6.1, 4.2, 0),
				F.glas,
				M.Glass
			)
		)
	end
	Perlenbucht.streifenDach(
		B,
		huette,
		cf * CFrame.new(0, 7, 0) * CFrame.Angles(0, math.pi / 2, 0),
		10.6,
		13.4,
		3.6,
		{ rgb(96, 140, 210), rgb(116, 162, 228) },
		5
	)
	-- Ofenrohr mit Rauch
	local rohr = B:saeule(huette, "Ofenrohr", (cf * CFrame.new(3.5, 8.2, 2)).Position, 4.4, 0.8, F.metall, M.Metal)
	B:saeule(huette, "Rohrkappe", (cf * CFrame.new(3.5, 12.5, 2)).Position, 0.4, 1.2, F.dunkel, M.Metal)
	B:partikel(rohr, "Rauch", rgb(235, 235, 240), 2, 2.5, 5, 2)
	-- Schild und Türlampe
	local tafel =
		B:teil(huette, "Schild", "Block", Vector3.new(5.2, 1.2, 0.25), cf * CFrame.new(0, 6.3, -4.65), F.creme)
	B:schrift(tafel, "Fischerhütte", Enum.NormalId.Front, rgb(60, 100, 170), 40)
	local lampe =
		B:teil(huette, "Tuerlampe", "Ball", Vector3.new(0.9, 0.9, 0.9), cf * CFrame.new(2.1, 5, -5), rgb(255, 236, 200))
	B:nachtlicht(lampe)
	B:licht(lampe, rgb(255, 220, 170), 22, 1.1)
	-- Veranda: Bank, Fässer, Kisten, Netz
	B.untergrund = y
	Perlenbucht.bank(B, huette, cf * CFrame.new(-3.8, 0, -6.2))
	B.untergrund = nil
	local fassPos = cf * Vector3.new(6.2, 0, -7.2)
	B:saeule(huette, "Fass", fassPos, 2.4, 1.9, F.holz, M.Wood, true)
	B:saeule(huette, "Reif", fassPos + Vector3.new(0, 1.8, 0), 0.2, 1.98, F.metall, M.Metal)
	local netzA = cf * Vector3.new(8.6, 0, 1)
	local netzB = cf * Vector3.new(8.6, 0, -4)
	for _, p in { netzA, netzB } do
		B:pfahl(huette, "Netzpfosten", p.X, p.Z, boden(p.X, p.Z) + 5, 0.4, F.holz, M.Wood)
	end
	local hNetz = (boden(netzA.X, netzA.Z) + boden(netzB.X, netzB.Z)) / 2 + 3.2
	local netz = B:teil(
		huette,
		"Netz",
		"Block",
		Vector3.new(0.15, 3.4, 5),
		CFrame.lookAt(
			Vector3.new((netzA.X + netzB.X) / 2, hNetz, (netzA.Z + netzB.Z) / 2),
			Vector3.new(netzB.X, hNetz, netzB.Z)
		) * CFrame.Angles(0, 0, 0.06),
		rgb(120, 170, 160),
		M.Fabric
	)
	netz.Transparency = 0.35
	for k = 0, 2 do
		local p = (netzA:Lerp(netzB, 0.25 + k * 0.25)) + Vector3.new(0, hNetz - 1.3 - netzA.Y, 0)
		B:teil(huette, "Schwimmer", "Ball", Vector3.new(0.6, 0.6, 0.6), CFrame.new(p + hutCF.RightVector * 0.3), F.rot)
	end
	-- Hütte mit Veranda, Netz und Fass: die Ecken liegen bis 15,6 von der Mitte entfernt
	table.insert(K.erg.Hindernisse, { x = hx, z = hz, r = 16 })
	B:flaeche("Fischerhuette", hx, hz, 8, 8, true)

	-- Briefkasten am Weg zwischen Hütte und Steg
	local bkR = (12 + 8 + rStart) / 2
	local seite = Vector3.new(-dz, 0, dx)
	local bkPos = Vector3.new(cx + dx * bkR, 0, cz + dz * bkR) + seite * 3.4
	local kasten = Perlenbucht.briefkasten(
		B,
		ordner,
		blickCF(bkPos.X, boden(bkPos.X, bkPos.Z) - 0.4, bkPos.Z, -seite.X, -seite.Z),
		601,
		F.lachs
	)
	table.insert(K.erg.Briefkaesten, kasten)
	table.insert(K.erg.Hindernisse, { x = bkPos.X, z = bkPos.Z, r = 3 })
	-- Weg und Steganfang für die Natur sperren
	for r = 18, rStart + 6, 6 do
		table.insert(K.erg.Hindernisse, { x = cx + dx * r, z = cz + dz * r, r = 5 })
	end
	-- Weg aus Holzplanken von der Veranda zum Steg (der Sockel der Veranda reicht bis r = 20,5)
	for r = 22, rStart - 1, 3 do
		local px, pz = cx + dx * r, cz + dz * r
		local w = math.atan2(dx, dz)
		B:teil(
			ordner,
			"Wegplanke",
			"Block",
			Vector3.new(3.2, 0.3, 1.6),
			Perlenbucht.bodenCF(px, pz, w, 1.6) * CFrame.new(0, 0.1, 0),
			F.holzHell,
			M.WoodPlanks,
			true
		)
		table.insert(K.erg.Wegpunkte, Vector3.new(px, boden(px, pz) + 0.5, pz))
	end
	for r = rStart + 4, rEnde, 8 do
		table.insert(K.erg.Wegpunkte, Vector3.new(cx + dx * r, STEG_Y + 0.5, cz + dz * r))
	end
	table.insert(K.erg.Wegpunkte, (cf * CFrame.new(0, 0.5, -6.5)).Position)

	-- Palmen, Riesenmuscheln, Schnecke
	for i, grad in { 20, 70, 125, 165, 265, 305, 345 } do
		local px, pz = richtung(grad)
		local r = abstandBis(cx, cz, px, pz, 1.4) * (0.55 + (i % 3) * 0.12)
		Perlenbucht.palme(B, ordner, cx + px * r, cz + pz * r, K.zufall, 1.05)
	end
	for i, grad in { 95, 150, 320 } do
		local px, pz = richtung(grad)
		local r = abstandBis(cx, cz, px, pz, 1.0)
		local mx, mz = cx + px * r, cz + pz * r
		Perlenbucht.muschel(
			B,
			ordner,
			mx,
			mz,
			3 + i * 0.4,
			({ F.rosaHell, F.aprikose, F.lavendel })[i],
			math.rad(grad) + math.pi / 2
		)
		table.insert(K.erg.Hindernisse, { x = mx, z = mz, r = 6 })
	end
	do
		local px, pz = richtung(45)
		local r = abstandBis(cx, cz, px, pz, 1.5)
		schnecke(B, ordner, cx + px * r, cz + pz * r, 0.7)
		table.insert(K.erg.Hindernisse, { x = cx + px * r, z = cz + pz * r, r = 5 })
	end
	for _ = 1, 8 do
		local w = K.zufall:NextNumber(0, 360)
		local px, pz = richtung(w)
		local r = abstandBis(cx, cz, px, pz, 0.3) - K.zufall:NextNumber(1, 6)
		local mx, mz = cx + px * r, cz + pz * r
		if boden(mx, mz) > 0.1 then
			Perlenbucht.muschel(B, ordner, mx, mz, K.zufall:NextNumber(0.6, 1), BUNT[math.floor(w) % #BUNT + 1], w)
		end
	end
end

----------------------------------------------------------------------
-- Palmeninsel
----------------------------------------------------------------------

-- Strandbar: offene Hütte mit Strohdach, Theke, Hockern und Regal. Theke zeigt Richtung -Z von cf.
local function strandbar(K, eltern, cf: CFrame)
	local B = K.B
	local bar = Instance.new("Model")
	bar.Name = "Strandbar"
	bar.Parent = eltern
	local tief, hoch = bodenSpanne(cf, 6.5, 6.5)
	local y = hoch + 0.5
	B:imBoden(
		B:teil(
			bar,
			"Boden",
			"Block",
			Vector3.new(12, y - tief + 1, 12),
			cf * CFrame.new(0, (y + tief - 1) / 2, 0),
			F.holzHell,
			M.WoodPlanks,
			true
		)
	)
	local c = cf + Vector3.new(0, y, 0)
	-- Die Pfosten reichen bis unter das Strohdach (das bei 5,2 vom Rand schon 0,75 höher liegt)
	for _, e in { { -5.2, -5.2 }, { 5.2, -5.2 }, { -5.2, 5.2 }, { 5.2, 5.2 } } do
		B:saeule(bar, "Pfosten", (c * CFrame.new(e[1], 0, e[2])).Position, 8.7, 0.8, F.stamm, M.Wood, true)
	end
	-- Theke vorne (Bambus-Optik: senkrechte Stäbe), Rückwand mit Regal
	B:teil(
		bar,
		"Theke",
		"Block",
		Vector3.new(9, 3.4, 1.4),
		c * CFrame.new(0, 1.7, -3.6),
		rgb(226, 196, 140),
		M.WoodPlanks,
		true
	)
	B:teil(bar, "Thekenplatte", "Block", Vector3.new(9.6, 0.35, 2), c * CFrame.new(0, 3.55, -3.7), F.holz, M.Wood, true)
	for k = -4, 4 do
		B:teil(
			bar,
			"Bambus",
			"Zylinder",
			Vector3.new(3.2, 0.45, 0.45),
			c * CFrame.new(k * 1, 1.6, -4.35) * CFrame.Angles(0, 0, math.pi / 2),
			rgb(206, 186, 120),
			M.Wood
		)
	end
	B:teil(
		bar,
		"Rueckwand",
		"Block",
		Vector3.new(10, 6, 0.4),
		c * CFrame.new(0, 3, 5),
		rgb(226, 196, 140),
		M.WoodPlanks,
		true
	)
	for _, h in { 2.6, 4.4 } do
		B:teil(bar, "Regal", "Block", Vector3.new(7, 0.25, 1.1), c * CFrame.new(0, h, 4.3), F.holz, M.Wood)
		for k = -3, 3 do
			local farbe = BIRNEN[(k + 4 + math.floor(h)) % #BIRNEN + 1]
			B:teil(
				bar,
				"Flasche",
				"Zylinder",
				Vector3.new(1.1, 0.5, 0.5),
				c * CFrame.new(k * 0.95, h + 0.65, 4.3) * CFrame.Angles(0, 0, math.pi / 2),
				farbe,
				M.Glass
			).Transparency =
				0.25
		end
	end
	-- Kokos-Cocktails auf der Theke
	for _, k in { -2.5, 0.5, 3 } do
		B:teil(bar, "Kokosbecher", "Ball", Vector3.new(0.9, 0.9, 0.9), c * CFrame.new(k, 4.1, -3.7), rgb(132, 96, 66))
		B:teil(bar, "Schirmchen", "Ei", Vector3.new(0.8, 0.2, 0.8), c * CFrame.new(k + 0.2, 4.9, -3.7), F.rosa)
	end
	-- Hocker vor der Theke (auf dem Boden der Bar)
	B.untergrund = y
	for _, k in { -3, 0, 3 } do
		B:imBoden(B:saeule(bar, "Hockerbein", (c * CFrame.new(k, -0.1, -5.6)).Position, 2.4, 0.4, F.holz, M.Wood, true))
		B:saeule(
			bar,
			"Hockersitz",
			(c * CFrame.new(k, 2.3, -5.6)).Position,
			0.4,
			1.6,
			F.rosaHell,
			M.SmoothPlastic,
			true
		)
	end
	B.untergrund = nil
	-- Strohdach in zwei Lagen (quadratische Pyramide)
	local dachBraun = { rgb(220, 186, 120), rgb(204, 168, 104) }
	B:kegel(bar, "Strohdach", (c * CFrame.new(0, 8, 0)).Position, 9.6, 3.2, 4, dachBraun, M.Fabric, math.pi / 4)
	B:kegel(
		bar,
		"Strohdach",
		(c * CFrame.new(0, 9.6, 0)).Position,
		5.4,
		2.8,
		4,
		{ dachBraun[2], dachBraun[1] },
		M.Fabric,
		math.pi / 4
	)
	-- Schild zwischen den beiden vorderen Pfosten
	local tafel = B:teil(bar, "Schild", "Block", Vector3.new(10.4, 1.5, 0.3), c * CFrame.new(0, 7.3, -5.4), F.vanille)
	B:schrift(tafel, "🍹 Strandbar", Enum.NormalId.Front, rgb(230, 110, 150), 40)
	local laterne =
		B:teil(bar, "Laterne", "Ball", Vector3.new(1, 1, 1), c * CFrame.new(-4.75, 6.6, -4.75), rgb(255, 214, 150))
	B:nachtlicht(laterne)
	B:licht(laterne, rgb(255, 200, 140), 26, 1.2)
	B:teil(bar, "Laternenhalter", "Block", Vector3.new(0.15, 0.9, 0.15), c * CFrame.new(-4.75, 7.4, -4.75), F.dunkel)
	-- Cocktailkarte: Tafel auf zwei Beinen links vor der Bar, leicht zum Eingang gedreht
	local tafelFuss = c * CFrame.new(-7.8, 0, -5.8)
	local g = boden(tafelFuss.X, tafelFuss.Z)
	local kartenCF = CFrame.new(tafelFuss.X, g, tafelFuss.Z) * c.Rotation * CFrame.Angles(0, math.rad(-25), 0)
	for _, x in { -1.3, 1.3 } do
		B:stab(
			bar,
			"Tafelbein",
			(kartenCF * CFrame.new(x, -0.5, 0.3)).Position,
			(kartenCF * CFrame.new(x, 5.6, 0.05)).Position,
			0.25,
			F.holz,
			M.Wood,
			"Block"
		)
	end
	local karte = B:teil(
		bar,
		"Cocktailkarte",
		"Block",
		Vector3.new(3.2, 4.4, 0.2),
		kartenCF * CFrame.new(0, 3.4, -0.1),
		rgb(46, 64, 58),
		M.Slate,
		true
	)
	local zeilen = { "🍹 Saftbar (alkoholfrei)" }
	for _, k in (Config.Cocktails and Config.Cocktails.Karte) or {} do
		table.insert(zeilen, string.format("%s  %d 💎", k.name, k.preis))
	end
	B:schrift(karte, table.concat(zeilen, "\n"), Enum.NormalId.Front, F.weiss, 50)
	table.insert(K.erg.Hindernisse, { x = tafelFuss.X, z = tafelFuss.Z, r = 3 })
	-- Für Cocktailbar.luau: Barkeeper, Bestellen und Effekte (Lage = Mitte des Bar-Bodens, vorne = -Z)
	bar:SetAttribute("Basis", c)
	Perlenbucht.markiere(bar, "Cocktailbar")
	return bar
end

local function baueLagerfeuer(K, eltern, x: number, z: number)
	local B = K.B
	local feuer = Instance.new("Model")
	feuer.Name = "Lagerfeuer"
	feuer.Parent = eltern
	local y = boden(x, z)
	for k = 0, 9 do
		local w = k / 10 * math.pi * 2
		local stein = B:teil(
			feuer,
			"Stein",
			"Ei",
			Vector3.new(1.4, 0.9, 1.2),
			CFrame.new(x + math.cos(w) * 2.4, y + 0.1, z + math.sin(w) * 2.4) * CFrame.Angles(0, w, 0),
			if k % 2 == 0 then F.steinDunkel else F.stein,
			M.Rock
		)
		B:imBoden(stein)
	end
	for k = 0, 2 do
		local w = k / 3 * math.pi * 2
		B:teil(
			feuer,
			"Scheit",
			"Zylinder",
			Vector3.new(3, 0.6, 0.6),
			CFrame.new(x, y + 0.6, z) * CFrame.Angles(0, w, 0) * CFrame.Angles(0, 0, 0.35),
			F.holzDunkel,
			M.Wood
		)
	end
	-- Flammen (leuchten immer leicht, nachts stärker)
	local glut =
		B:teil(feuer, "Glut", "Ball", Vector3.new(1.6, 1.6, 1.6), CFrame.new(x, y + 0.3, z), rgb(255, 140, 60), M.Neon)
	local flamme =
		B:teil(feuer, "Flamme", "Ei", Vector3.new(1.3, 2.6, 1.3), CFrame.new(x, y + 1.6, z), rgb(255, 176, 80), M.Neon)
	flamme.Transparency = 0.25
	B:teil(
		feuer,
		"Flamme",
		"Ei",
		Vector3.new(0.8, 1.6, 0.8),
		CFrame.new(x + 0.3, y + 1.3, z - 0.2),
		rgb(255, 226, 120),
		M.Neon
	).Transparency =
		0.2
	B:partikel(glut, "Glitzer", rgb(255, 170, 80), 8, 0.5, 1.6, 4)
	B:partikel(flamme, "Rauch", rgb(200, 200, 205), 2, 2, 4, 2.5)
	-- Sitzstämme
	for k = 0, 2 do
		local w = k / 3 * math.pi * 2 + 0.5
		local sx, sz = x + math.cos(w) * 6, z + math.sin(w) * 6
		local sy = boden(sx, sz)
		B:imBoden(
			B:teil(
				feuer,
				"Sitzstamm",
				"Zylinder",
				Vector3.new(5, 1.6, 1.6),
				CFrame.new(sx, sy + 0.5, sz) * CFrame.Angles(0, -w + math.pi / 2, 0),
				F.stamm,
				M.Wood,
				true
			)
		)
	end
	table.insert(K.erg.Hindernisse, { x = x, z = z, r = 9 })
	K.B:flaeche("Lagerfeuer", x, z, 7.5, 7.5, true)
	-- Wegpunkt in der Lücke zwischen dem ersten und zweiten Sitzstamm
	local wx, wz = x + math.cos(0.5 + math.pi / 3) * 3.5, z + math.sin(0.5 + math.pi / 3) * 3.5
	table.insert(K.erg.Wegpunkte, Vector3.new(wx, boden(wx, wz) + 0.5, wz))
end

-- Hängematte zwischen zwei Punkten (Stamm-Mitten am Boden)
local function haengematte(K, eltern, a: Vector3, b: Vector3)
	local B = K.B
	local modell = Instance.new("Model")
	modell.Name = "Haengematte"
	modell.Parent = eltern
	local ha, hb = a + Vector3.new(0, 4.6, 0), b + Vector3.new(0, 4.6, 0)
	local d = (hb - ha)
	local tiefster = (ha + hb) / 2 - Vector3.new(0, 2.2, 0)
	local p1 = ha:Lerp(hb, 0.22) - Vector3.new(0, 1.4, 0)
	local p2 = ha:Lerp(hb, 0.78) - Vector3.new(0, 1.4, 0)
	B:stab(modell, "Seil", ha, p1, 0.2, F.creme, M.Fabric, "Zylinder")
	B:stab(modell, "Seil", hb, p2, 0.2, F.creme, M.Fabric, "Zylinder")
	local farben = { F.rosa, F.himmel }
	local function tuch(von, bis, i)
		local stueck = B:stab(modell, "Tuch", von, bis, 0.2, farben[i], M.Fabric, "Block")
		if stueck then
			stueck.Size = Vector3.new(2.6, 0.2, (bis - von).Magnitude + 0.3)
		end
	end
	tuch(p1, tiefster, 1)
	tuch(tiefster, p2, 2)
	B:teil(
		modell,
		"Kissen",
		"Ei",
		Vector3.new(2.2, 0.7, 1.4),
		CFrame.lookAt(p1 + d.Unit * 1 + Vector3.new(0, 0.4, 0), p2 + Vector3.new(0, 0.4, 0)),
		F.weiss,
		M.Fabric
	)
end

local function bauePalmeninsel(K)
	local insel = inselDaten("Palmeninsel")
	if not insel then
		return
	end
	local B = K.B
	local ordner = Instance.new("Folder")
	ordner.Name = "Palmeninsel"
	ordner.Parent = K.ordner
	local cx, cz = insel.x, insel.z

	-- Steg mit Anleger für das Inselboot (Richtung Stadt)
	bootssteg(K, ordner, "Palmeninsel")

	-- Strandbar etwas nördlich der Mitte, Theke Richtung Norden (zur Bucht)
	local barX, barZ = cx + 2, cz - 6
	strandbar(K, ordner, blickCF(barX, 0, barZ, 0, -1))
	table.insert(K.erg.Hindernisse, { x = barX, z = barZ, r = 10 })
	B:flaeche("Strandbar", barX, barZ, 6.5, 6.5, true)
	table.insert(K.erg.Wegpunkte, Vector3.new(barX, boden(barX, barZ - 10) + 0.5, barZ - 10))

	-- Lagerfeuer östlich davon
	local fx, fz = cx + 22, cz + 4
	baueLagerfeuer(K, ordner, fx, fz)

	-- Palmen rundherum, zwei davon tragen die Hängematte
	local mattenA, mattenB
	for i, grad in { 0, 40, 85, 130, 175, 205, 240, 290, 325 } do
		local px, pz = richtung(grad)
		local r = abstandBis(cx, cz, px, pz, 1.2) * (if i % 2 == 0 then 0.62 else 0.78)
		local x, z = cx + px * r, cz + pz * r
		local frei = true
		for _, f in B.flaechen do
			if math.abs(x - f.x) < f.rx + 2.5 and math.abs(z - f.z) < f.rz + 2.5 then
				frei = false
			end
		end
		if frei then
			Perlenbucht.palme(B, ordner, x, z, K.zufall, 1.1)
		end
	end
	do
		-- Hängematte im Südwesten zwischen zwei eigenen Palmen
		local px, pz = richtung(220)
		local r = abstandBis(cx, cz, px, pz, 1.6) * 0.55
		local mx, mz = cx + px * r, cz + pz * r
		local qx, qz = richtung(130) -- quer zur Richtung
		mattenA = Vector3.new(mx + qx * 5.5, boden(mx + qx * 5.5, mz + qz * 5.5), mz + qz * 5.5)
		mattenB = Vector3.new(mx - qx * 5.5, boden(mx - qx * 5.5, mz - qz * 5.5), mz - qz * 5.5)
		local stammZufall = Random.new(606)
		for _, p in { mattenA, mattenB } do
			Perlenbucht.palme(K.B, ordner, p.X, p.Z, stammZufall, 0.95)
		end
		haengematte(K, ordner, mattenA, mattenB)
		table.insert(K.erg.Hindernisse, { x = mx, z = mz, r = 8 })
	end

	-- Muscheln und ein paar Kokosnüsse am Strand
	for _ = 1, 7 do
		local w = K.zufall:NextNumber(0, 360)
		local px, pz = richtung(w)
		local r = abstandBis(cx, cz, px, pz, 0.3) - K.zufall:NextNumber(1, 5)
		local mx, mz = cx + px * r, cz + pz * r
		if boden(mx, mz) > 0.1 then
			Perlenbucht.muschel(B, ordner, mx, mz, K.zufall:NextNumber(0.6, 1), BUNT[math.floor(w) % #BUNT + 1], w)
		end
	end
	-- Sonnenschirm mit Liegestühlen vor der Bar
	local sx, sz = barX + 13, barZ - 12
	if boden(sx, sz) > 0.3 then
		Perlenbucht.sonnenschirm(B, ordner, sx, sz, F.mint, F.weiss)
		for _, s in { -1, 1 } do
			Perlenbucht.liegestuhl(
				B,
				ordner,
				Perlenbucht.bodenCF(sx + s * 2.1, sz - 1.5, math.pi, 6),
				if s < 0 then F.mint else F.rosaHell
			)
		end
		table.insert(K.erg.Hindernisse, { x = sx, z = sz - 1, r = 6 })
	end
end

----------------------------------------------------------------------
-- Schatzinsel
----------------------------------------------------------------------

-- Kleiner Leuchtturm (rosa-weiß gestreift), Tür Richtung (tx, tz)
local function leuchtturm(K, eltern, x: number, z: number, tx: number, tz: number)
	local B = K.B
	local turm = Instance.new("Model")
	turm.Name = "Leuchtturm"
	turm.Parent = eltern
	local tief, hoch = bodenSpanne(CFrame.new(x, 0, z), 4.2, 4.2)
	local y = hoch + 0.8
	B:imBoden(
		B:saeule(turm, "Sockel", Vector3.new(x, tief - 1.2, z), y - tief + 1.2, 8.4, F.stein, M.Cobblestone, true)
	)
	local ring = 4
	for i = 0, ring - 1 do
		local d = 6.2 - i * 0.55
		B:saeule(
			turm,
			"Turm",
			Vector3.new(x, y + i * 3.6, z),
			3.62,
			d,
			if i % 2 == 0 then F.rosa else F.weiss,
			M.SmoothPlastic,
			true
		)
	end
	local yg = y + ring * 3.6
	B:saeule(turm, "Galerie", Vector3.new(x, yg, z), 0.5, 7.6, F.weiss, M.SmoothPlastic, true)
	for k = 0, 7 do
		local w1, w2 = k / 8 * math.pi * 2, (k + 1) / 8 * math.pi * 2
		local p1 = Vector3.new(x + math.cos(w1) * 3.6, yg + 0.5, z + math.sin(w1) * 3.6)
		local p2 = Vector3.new(x + math.cos(w2) * 3.6, yg + 0.5, z + math.sin(w2) * 3.6)
		B:saeule(turm, "Gelaenderpfosten", p1, 1.6, 0.25, F.weiss)
		B:stab(
			turm,
			"Gelaender",
			p1 + Vector3.new(0, 1.6, 0),
			p2 + Vector3.new(0, 1.6, 0),
			0.25,
			F.weiss,
			M.SmoothPlastic,
			"Zylinder"
		)
	end
	B:saeule(turm, "Laternenhaus", Vector3.new(x, yg + 0.5, z), 3.2, 3.6, F.glas, M.Glass).Transparency = 0.45
	local lampe =
		B:teil(turm, "Leuchtfeuer", "Ball", Vector3.new(2, 2, 2), CFrame.new(x, yg + 2.1, z), rgb(255, 236, 170))
	B:nachtlicht(lampe)
	B:licht(lampe, rgb(255, 226, 160), 40, 1.6)
	B:teil(turm, "Kuppel", "Ei", Vector3.new(4.6, 2.6, 4.6), CFrame.new(x, yg + 3.8, z), rgb(236, 120, 150))
	B:teil(turm, "Spitze", "Ball", Vector3.new(0.8, 0.8, 0.8), CFrame.new(x, yg + 5.2, z), F.gold)
	-- Tür und Fensterchen Richtung Inselmitte
	local d = Vector3.new(tx - x, 0, tz - z)
	if d.Magnitude < 0.1 then
		d = Vector3.new(0, 0, -1)
	end
	local cf = CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(x, y, z) + d.Unit)
	B:teil(turm, "Tuer", "Block", Vector3.new(1.8, 3.2, 0.4), cf * CFrame.new(0, 1.6, -3.05), F.holz, M.WoodPlanks)
	B:teil(turm, "Tuerbogen", "Ei", Vector3.new(1.8, 1, 0.4), cf * CFrame.new(0, 3.2, -3.05), F.holz, M.WoodPlanks)
	for _, h in { 6.5, 10.5 } do
		B:fenster(
			B:teil(
				turm,
				"Fenster",
				"Block",
				Vector3.new(1, 1.4, 0.3),
				cf * CFrame.new(0, h, -(3.1 - h * 0.06)),
				F.glas,
				M.Glass
			)
		)
	end
	table.insert(K.erg.Hindernisse, { x = x, z = z, r = 7 })
	B:flaeche("Leuchtturm", x, z, 4.2, 4.2, true)
end

-- Offene Schatzkiste voller leuchtender Perlen; Vorderseite Richtung -Z von cf
local function schatzkiste(K, eltern, cf: CFrame)
	local B = K.B
	local kiste = Instance.new("Model")
	kiste.Name = "Schatzkiste"
	kiste.Parent = eltern
	local braun = rgb(150, 100, 70)
	local k = cf * CFrame.new(0, -0.3, 0)
	B:imBoden(
		B:teil(kiste, "Truhe", "Block", Vector3.new(5, 2.6, 3.4), k * CFrame.new(0, 1.3, 0), braun, M.WoodPlanks, true)
	)
	for _, sx in { -1.7, 1.7 } do
		B:teil(kiste, "Beschlag", "Block", Vector3.new(0.4, 2.66, 3.46), k * CFrame.new(sx, 1.3, 0), F.gold, M.Metal)
	end
	B:teil(kiste, "Schloss", "Block", Vector3.new(0.8, 1, 0.3), k * CFrame.new(0, 2, -1.8), F.gold, M.Metal)
	-- Deckel nach hinten aufgeklappt (Scharnier an der oberen Hinterkante)
	local scharnier = k * CFrame.new(0, 2.6, 1.7) * CFrame.Angles(math.rad(105), 0, 0)
	B:teil(
		kiste,
		"Deckel",
		"Block",
		Vector3.new(5, 0.5, 3.4),
		scharnier * CFrame.new(0, 0.25, -1.7),
		braun,
		M.WoodPlanks
	)
	B:teil(
		kiste,
		"Deckelbeschlag",
		"Block",
		Vector3.new(5.06, 0.56, 0.4),
		scharnier * CFrame.new(0, 0.25, -3.1),
		F.gold,
		M.Metal
	)
	-- Perlen: immer leuchtend (Neon); die mittlere schaltet nachts zusätzlich ein Licht an
	local perlenFarben = { F.weiss, rgb(255, 214, 236), rgb(230, 214, 255), rgb(255, 246, 214) }
	local n = 0
	for ix = -2, 2 do
		for iz = -1, 1 do
			n += 1
			local g = 0.8 + ((ix + iz) % 3) * 0.15
			local hoehe = 2.5 + (1 - math.abs(ix) * 0.2) * 0.4
			B:teil(
				kiste,
				"Perle",
				"Ball",
				Vector3.new(g, g, g),
				k * CFrame.new(ix * 0.85, hoehe, iz * 0.9),
				perlenFarben[n % #perlenFarben + 1],
				M.Neon
			)
		end
	end
	local mitte = B:teil(
		kiste,
		"Perlenglanz",
		"Ball",
		Vector3.new(1.3, 1.3, 1.3),
		k * CFrame.new(0, 3.3, 0),
		rgb(255, 230, 245),
		M.Neon
	)
	B:nachtlicht(mitte)
	B:licht(mitte, rgb(255, 210, 240), 20, 1.4)
	B:partikel(mitte, "Glitzer", rgb(255, 244, 200), 6, 0.6, 1.8, 1.5)
	-- Goldmünzen, Schaufel und das rote X
	for i = 1, 7 do
		local w = i * 0.9
		local p = cf * Vector3.new(math.cos(w) * (3.2 + i * 0.25), 0, math.sin(w) * (2.6 + i * 0.2))
		B:teil(
			kiste,
			"Muenze",
			"Zylinder",
			Vector3.new(0.15, 0.7, 0.7),
			CFrame.new(p.X, boden(p.X, p.Z) + 0.02, p.Z) * CFrame.Angles(0, w, math.pi / 2 + 0.1),
			F.gold,
			M.Metal
		)
	end
	local sp = cf * Vector3.new(3.8, 0, 1.5)
	local sy = boden(sp.X, sp.Z)
	B:stab(
		kiste,
		"Schaufelstiel",
		Vector3.new(sp.X, sy - 0.5, sp.Z),
		Vector3.new(sp.X + 0.8, sy + 3.6, sp.Z + 0.6),
		0.25,
		F.holz,
		M.Wood,
		"Zylinder"
	)
	B:teil(
		kiste,
		"Schaufelblatt",
		"Block",
		Vector3.new(1.2, 1.3, 0.12),
		CFrame.new(sp.X - 0.05, sy - 0.2, sp.Z - 0.05) * CFrame.Angles(0, 0.6, 0.18),
		F.metall,
		M.Metal
	)
	local xp = cf * Vector3.new(0, 0, -5)
	local xcf = Perlenbucht.bodenCF(xp.X, xp.Z, 0, 4)
	for _, w in { math.rad(45), math.rad(-45) } do
		B:teil(
			kiste,
			"X",
			"Block",
			Vector3.new(0.6, 0.12, 4),
			xcf * CFrame.Angles(0, w, 0) * CFrame.new(0, 0.04, 0),
			F.rot,
			M.SmoothPlastic
		)
	end
end

-- Gestrandetes Schiffswrack (schräg im Sand, halb im Wasser). cf am Boden, Bug Richtung -Z.
local function schiffswrack(K, eltern, cf: CFrame)
	local B = K.B
	local wrack = Instance.new("Model")
	wrack.Name = "Schiffswrack"
	wrack.Parent = eltern
	local dunkel = rgb(128, 92, 68)
	local s = cf * CFrame.new(0, -1.2, 0) * CFrame.Angles(0.06, 0, 0.32) -- schief eingesunken
	B:imBoden(B:teil(wrack, "Rumpf", "Ei", Vector3.new(8, 5, 22), s, dunkel, M.WoodPlanks, true))
	B:teil(wrack, "Deck", "Block", Vector3.new(6.4, 0.4, 15), s * CFrame.new(0, 1.9, 0.5), F.holz, M.WoodPlanks, true)
	B:teil(wrack, "Loch", "Block", Vector3.new(2.4, 0.45, 3), s * CFrame.new(-1, 1.92, -2), rgb(70, 50, 40))
	B:teil(
		wrack,
		"Achterdeck",
		"Block",
		Vector3.new(6, 2.6, 4.2),
		s * CFrame.new(0, 3.2, 6.6),
		dunkel,
		M.WoodPlanks,
		true
	)
	B:teil(wrack, "Achterreling", "Block", Vector3.new(6.2, 0.4, 4.4), s * CFrame.new(0, 4.7, 6.6), F.holzHell, M.Wood)
	for _, z in { -5, -1, 3 } do
		B:teil(wrack, "Bullauge", "Zylinder", Vector3.new(0.3, 1, 1), s * CFrame.new(3.65, 0.6, z), rgb(70, 60, 60))
	end
	-- abgebrochener Mast mit zerrissenem Segel, der obere Teil liegt im Sand
	local fuss = (s * CFrame.new(0, 2, -2)).Position
	local spitze = (s * CFrame.new(0.4, 10, -2.6)).Position
	B:stab(wrack, "Mast", fuss, spitze, 0.8, F.holz, M.Wood, "Zylinder")
	B:teil(
		wrack,
		"Segel",
		"Block",
		Vector3.new(0.12, 4.4, 4.8),
		s * CFrame.new(0.3, 7, 0.1) * CFrame.Angles(0, 0, 0.08),
		F.creme,
		M.Fabric
	)
	B:teil(wrack, "Segelfetzen", "Keil", Vector3.new(0.12, 2, 3), s * CFrame.new(0.3, 4, 1.4), F.creme, M.Fabric)
	local liegend = cf * CFrame.new(6.5, 0, -4)
	local ly = boden(liegend.X, liegend.Z)
	B:teil(
		wrack,
		"Mastrest",
		"Zylinder",
		Vector3.new(8, 0.7, 0.7),
		CFrame.new(liegend.X, ly + 0.15, liegend.Z) * cf.Rotation * CFrame.Angles(0, 0.4, 0),
		F.holz,
		M.Wood
	)
	B:teil(
		wrack,
		"Wimpel",
		"Keil",
		Vector3.new(0.08, 1, 1.8),
		CFrame.new(spitze + Vector3.new(0, 0.2, 0.6)) * cf.Rotation,
		F.rosa,
		M.Fabric
	)
	-- abgebrochene Spanten am Bug, nach außen gebogen
	for _, sx in { -1, 1 } do
		for _, z in { -7.2, -8.8 } do
			local unten = (s * CFrame.new(sx * 2.6, 0.8, z)).Position
			local oben = (s * CFrame.new(sx * 3.5, 3.4 + (z + 8) * 0.4, z)).Position
			B:stab(wrack, "Spant", unten, oben, 0.45, dunkel, M.Wood, "Block")
		end
	end
	-- Treibgut daneben
	local f1 = cf * Vector3.new(-6.5, 0, 2)
	Perlenbucht.fass(B, wrack, f1.X, f1.Z, rgb(170, 120, 84))
	local k1 = cf * Vector3.new(-6, 0, -3.5)
	Perlenbucht.kiste(B, wrack, k1.X, k1.Z, 0.5, 2)
	local p0 = cf.Position
	table.insert(K.erg.Hindernisse, { x = p0.X, z = p0.Z, r = 14 })
end

-- Flaschenpost am Spülsaum
local function flaschenpost(K, eltern, x: number, z: number, drehung: number)
	local B = K.B
	local modell = Instance.new("Model")
	modell.Name = "Flaschenpost"
	modell.Parent = eltern
	local cf = CFrame.new(x, boden(x, z) + 0.2, z) * CFrame.Angles(0, drehung, 0) * CFrame.Angles(0, 0, 0.12)
	local flasche = B:teil(modell, "Flasche", "Zylinder", Vector3.new(1.8, 0.8, 0.8), cf, rgb(170, 230, 200), M.Glass)
	flasche.Transparency = 0.35
	B:teil(
		modell,
		"Hals",
		"Zylinder",
		Vector3.new(0.6, 0.35, 0.35),
		cf * CFrame.new(1.15, 0, 0),
		rgb(170, 230, 200),
		M.Glass
	).Transparency =
		0.35
	B:teil(modell, "Korken", "Zylinder", Vector3.new(0.3, 0.32, 0.32), cf * CFrame.new(1.55, 0, 0), F.holz, M.Wood)
	B:teil(
		modell,
		"Brief",
		"Zylinder",
		Vector3.new(1.2, 0.4, 0.4),
		cf * CFrame.new(-0.1, 0, 0),
		F.creme,
		M.SmoothPlastic
	)
	B:teil(modell, "Band", "Zylinder", Vector3.new(0.12, 0.43, 0.43), cf * CFrame.new(-0.1, 0, 0), F.rot)
	B:partikel(flasche, "Glitzer", rgb(220, 250, 255), 1.5, 0.4, 1.2, 0.6)
end

local function baueSchatzinsel(K)
	local insel = inselDaten("Schatzinsel")
	if not insel then
		return
	end
	local B = K.B
	local ordner = Instance.new("Folder")
	ordner.Name = "Schatzinsel"
	ordner.Parent = K.ordner
	local cx, cz = insel.x, insel.z

	-- Steg mit Anleger für das Inselboot (Richtung Stadt)
	bootssteg(K, ordner, "Schatzinsel")

	-- Schatzkiste in der Mitte, Vorderseite nach Norden
	schatzkiste(K, ordner, CFrame.new(cx - 3, boden(cx - 3, cz - 2), cz - 2))
	table.insert(K.erg.Hindernisse, { x = cx - 3, z = cz - 4, r = 8 })
	B:flaeche("Schatzkiste", cx - 3, cz - 3, 5, 5, true)
	table.insert(K.erg.Wegpunkte, Vector3.new(cx - 3, boden(cx - 3, cz - 10) + 0.5, cz - 10))

	-- Leuchtturm im Südosten
	do
		local px, pz = richtung(55)
		local r = abstandBis(cx, cz, px, pz, 1.6) - 5
		leuchtturm(K, ordner, cx + px * r, cz + pz * r, cx, cz)
	end
	-- Schiffswrack am Weststrand, Bug zeigt ins Wasser
	do
		local px, pz = richtung(195)
		local r = abstandBis(cx, cz, px, pz, 0.6)
		local wx, wz = cx + px * r, cz + pz * r
		local cf = CFrame.lookAt(Vector3.new(wx, boden(wx, wz), wz), Vector3.new(wx + px, boden(wx, wz), wz + pz))
			* CFrame.Angles(0, math.rad(35), 0)
		schiffswrack(K, ordner, cf)
	end
	-- Flaschenpost am Nordstrand
	do
		local px, pz = richtung(290)
		local r = abstandBis(cx, cz, px, pz, 0.3)
		flaschenpost(K, ordner, cx + px * r, cz + pz * r, 0.8)
	end
	-- ein paar Palmen und Muscheln
	for i, grad in { 100, 150, 250, 330 } do
		local px, pz = richtung(grad)
		local r = abstandBis(cx, cz, px, pz, 1.4) * (if i % 2 == 0 then 0.6 else 0.75)
		Perlenbucht.palme(B, ordner, cx + px * r, cz + pz * r, K.zufall, 1)
	end
	for _ = 1, 5 do
		local w = K.zufall:NextNumber(0, 360)
		local px, pz = richtung(w)
		local r = abstandBis(cx, cz, px, pz, 0.3) - K.zufall:NextNumber(1, 4)
		local mx, mz = cx + px * r, cz + pz * r
		if boden(mx, mz) > 0.1 then
			Perlenbucht.muschel(B, ordner, mx, mz, K.zufall:NextNumber(0.6, 1), BUNT[math.floor(w) % #BUNT + 1], w)
		end
	end
	-- Schild
	local sx, sz = cx - 3, cz - 16
	if boden(sx, sz) > 0.3 then
		local sy = boden(sx, sz)
		B:imBoden(
			B:teil(
				ordner,
				"Schildpfahl",
				"Block",
				Vector3.new(0.4, 5, 0.4),
				CFrame.new(sx, sy + 1.6, sz),
				F.holz,
				M.Wood
			)
		)
		local schild = B:teil(
			ordner,
			"Inselschild",
			"Block",
			Vector3.new(4.4, 1.6, 0.25),
			CFrame.new(sx, sy + 3.6, sz) * CFrame.Angles(0, 0, 0.06),
			F.holzHell,
			M.WoodPlanks
		)
		B:schrift(schild, "💎 Schatzinsel", Enum.NormalId.Front, F.dunkel, 40)
		table.insert(K.erg.Hindernisse, { x = sx, z = sz, r = 3.5 })
	end
end

----------------------------------------------------------------------
-- Alles bauen
----------------------------------------------------------------------

-- Baut alle drei Inseln in einen eigenen Ordner und liefert das ZonenErgebnis.
-- Flache Teile, unter denen kein Gras durchstechen soll (Hüttensockel, Wegplanken, Strandbar-Boden,
-- X-Markierung): als waagrechte Pflaster-Fläche melden (Mitte, Drehung nur um die Hochachse).
local FLACHE_TEILE = { Sockel = true, Wegplanke = true, Boden = true, X = true }
local function flachAlsPflaster(wurzel: Instance, liste: { any })
	for _, teil in wurzel:GetDescendants() do
		if not (teil:IsA("BasePart") and FLACHE_TEILE[teil.Name]) then
			continue
		end
		local cf, g = teil.CFrame, teil.Size
		local achsen = { { cf.RightVector, g.X }, { cf.UpVector, g.Y }, { cf.LookVector, g.Z } }
		local dicke, beste = 1, -1
		for i, a in achsen do
			if math.abs(a[1].Y) > beste then
				dicke, beste = i, math.abs(a[1].Y)
			end
		end
		local flach = {}
		for i, a in achsen do
			if i ~= dicke then
				table.insert(flach, a)
			end
		end
		local r = flach[1][1]
		if r.X * r.X + r.Z * r.Z > 1e-6 then
			local winkel = math.atan2(-r.Z, r.X) -- CFrame.Angles(0, w, 0).RightVector = (cos w, 0, -sin w)
			table.insert(liste, {
				cf = CFrame.new(teil.Position) * CFrame.Angles(0, winkel, 0),
				groesse = Vector3.new(flach[1][2], 1, flach[2][2]),
			})
		end
	end
end

function Inseln.bauen(ordner: Instance)
	local zone = Instance.new("Folder")
	zone.Name = "Inseln"
	zone.Parent = ordner
	local B = Perlenbucht.Bauer.neu(4)
	Inseln._pruef = B -- nur für den Selbsttest
	local K = {
		B = B,
		ordner = zone,
		zufall = Random.new(601),
		erg = { Briefkaesten = {}, Parkplaetze = {}, Wegpunkte = {}, Hindernisse = {} },
	}
	B.hindernisse = K.erg.Hindernisse -- Palmen tragen sich selbst ein
	for _, schritt in
		{
			{ "Muschelinsel", baueMuschelinsel },
			{ "Palmeninsel", bauePalmeninsel },
			{ "Schatzinsel", baueSchatzinsel },
		}
	do
		local ok, fehler = pcall(schritt[2], K)
		if not ok then
			B.untergrund = nil
			warn("[Inseln] " .. schritt[1] .. " fehlgeschlagen: " .. tostring(fehler))
		end
	end
	K.erg.Pflaster = {}
	local ok, fehler = pcall(flachAlsPflaster, zone, K.erg.Pflaster)
	if not ok then
		warn("[Inseln] Pflaster fehlgeschlagen: " .. tostring(fehler))
	end
	print(string.format("[Inseln] fertig: %d Teile, %d Lichter", B.teile, B.lichter))
	return K.erg
end

return Inseln
