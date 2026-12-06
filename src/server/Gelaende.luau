-- Gelaende: baut das Gelände (Terrain) rund um die Stadtinsel.
--
-- Alles richtet sich nach dem gemeinsamen Bauplan `Weltkarte` (src/shared/Weltkarte.luau):
--   1. Meer: außerhalb des Würfels, den die Stadt schon mit Wasser füllt, wird bis zur
--      Weltgrenze Meer (Wasser über Sandboden) aufgefüllt.
--   2. Höhenfeld: für jedes Rechteck in `Weltkarte.GelaendeBereiche` wird das Gelände in
--      Stücken von 64 x 64 Studs (Raster 4 Studs) geschrieben: Boden, Wasser (Meer, Bach, Teich)
--      und das passende Material (Gras, Sand, Fels, Schnee, Karamell am Vulkan ...).
--      Nahe Stücke zuerst, damit man um die Stadt herum schnell etwas sieht.
--   3. Die Stadtinsel (Radius `Weltkarte.STADT.schutz` um die Mitte) wird nie verändert.
--
-- API:
--   Gelaende.bauen()              baut alles (wartet zwischendurch, also mit task.spawn starten)
--   Gelaende.fertig(): boolean    ist das Gelände fertig?
--   Gelaende.warten(timeout?)     wartet, bis es fertig ist (true) oder die Zeit um ist (false)
--   Gelaende.wartenBereich(x0, z0, x1, z1, timeout?)  wie warten, aber nur bis alle Stücke über diesem
--                                 Rechteck geschrieben sind (Glitzerdom: Einrasten auf die Höhlenwand)
--   Gelaende.pflasterHinzufuegen(liste)  Flächen der Orte, unter denen Erde statt Gras liegt
--                                 (vor Gelaende.bauen() aufrufen)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)

local Gelaende = {}

----------------------------------------------------------------------
-- Einstellungen
----------------------------------------------------------------------

local AUFLOESUNG = 4 -- Größe einer Gelände-Zelle (Voxel) in Studs; Roblox erlaubt nur 4
local STUECK = 64 -- Kantenlänge eines Stücks in Studs
local ZELLEN = STUECK // AUFLOESUNG -- Zellen pro Stück und Richtung (16)

-- Die Stadt füllt schon den Würfel x, z in [-1024, 1024] mit Meer (Wasser y -24..0, Sand -36..-24)
local STADT_MEER = 1024
local MEER_GRUND = -24 -- Unterkante des Wassers = Oberkante des Sandbodens
local SAND_UNTEN = -36

-- Höhe des Wasserspiegels im Meer (Oberkante des Wassers)
local MEER_SPIEGEL = Weltkarte.MEER or 0
local GRENZE = Weltkarte.GRENZE or 2600
local SCHUTZ = (Weltkarte.STADT and Weltkarte.STADT.schutz) or 296
local STADT_X = (Weltkarte.STADT and Weltkarte.STADT.x) or 0
local STADT_Z = (Weltkarte.STADT and Weltkarte.STADT.z) or 0

-- Wie dick ist die oberste (sichtbare) Schicht, wie tief reicht die Unterschicht?
local OBERSCHICHT = 3 -- Studs unter der tiefsten Stelle ringsum: noch Oberflächen-Material
local UNTERSCHICHT = 10 -- darunter so viele Studs Unterschicht (z. B. Erde), dann Fels

-- Spalten-Ergebnis "kein Wasser"
local KEIN_WASSER = -math.huge

-- Zeitbudget pro Frame (Sekunden), wenn Stücke übersprungen werden
local FRAME_BUDGET = 0.010

----------------------------------------------------------------------
-- Materialien
----------------------------------------------------------------------

local M = Enum.Material

-- Bodenart (Text aus Weltkarte.bodenArt) -> sichtbares Material oben
local MAT_OBEN = {
	Sand = M.Sand,
	Gras = M.Grass, -- nur Grass bekommt das wehende hohe Gras der Terrain-Dekoration
	Wiese = M.Grass, -- im Wechsel mit LeafyGrass (siehe wieseMaterial)
	Wald = M.LeafyGrass,
	Fels = M.Rock,
	Schnee = M.Snow,
	Vulkan = M.Sandstone, -- Karamell (Farbe stellt der Integrator ein)
	Krater = M.Basalt,
	Erde = M.Ground,
	Kies = M.Cobblestone, -- Bachbett (Pebble gibt es nur für Teile, nicht für Terrain)
	Meeresgrund = M.Sand,
}

-- direkt darunter (sichtbar an Böschungen und Kanten)
local MAT_UNTER = {
	Sand = M.Sand,
	Gras = M.Ground,
	Wiese = M.Ground,
	Wald = M.Ground,
	Fels = M.Rock,
	Schnee = M.Rock,
	Vulkan = M.Sandstone,
	Krater = M.Basalt,
	Erde = M.Ground,
	Kies = M.Ground,
	Meeresgrund = M.Sand,
}

-- tief unten
local MAT_TIEF = {
	Sand = M.Sand,
	Gras = M.Rock,
	Wiese = M.Rock,
	Wald = M.Rock,
	Fels = M.Rock,
	Schnee = M.Rock,
	Vulkan = M.Sandstone,
	Krater = M.Basalt,
	Erde = M.Rock,
	Kies = M.Rock,
	Meeresgrund = M.Sand,
}

-- Unter Straßen (und ihrem Rand) kein Gras: sonst wachsen Grashalme durch die Fahrbahn.
local MAT_STRASSENBETT = M.Ground

-- Höhlenwand der Naturhöhlen (Hohlräume mit form): nur dort, Atmosphaere.luau färbt es dunkel-violett
local MAT_RINDE = M.Slate

----------------------------------------------------------------------
-- Gepflasterte Flächen der Orte (Einfahrten, Hauswege, Höfe, Beete)
----------------------------------------------------------------------
-- Die Orte auf dem Festland melden Flächen, unter denen kein hohes Gras wachsen soll.
-- Dort wird statt Gras Erde (Ground) gesetzt. Muss vor Gelaende.bauen() gemeldet werden.

local PFLASTER_RAND = 1.5 -- so viel Rand um jede Fläche bekommt auch noch Erde
local pflaster = {} -- { { minX, maxX, minZ, maxZ, px, pz, rx, rz, vx, vz, hx, hz } }

-- Nimmt zwei Formen an: { cf = CFrame, groesse = Vector3 } (gedrehte Fläche, Größe in X und Z)
-- oder { x0 =, x1 =, z0 =, z1 = } (achsparalleles Rechteck). Ungültiges wird übersprungen.
function Gelaende.pflasterHinzufuegen(liste)
	if typeof(liste) ~= "table" then
		return
	end
	for _, f in liste do
		if typeof(f) ~= "table" then
			continue
		end
		if typeof(f.cf) == "CFrame" and typeof(f.groesse) == "Vector3" then
			local p = f.cf.Position
			local r = f.cf.RightVector
			local v = f.cf.LookVector
			-- waagrechte Anteile der Achsen (die Flächen liegen flach)
			local rl = math.sqrt(r.X * r.X + r.Z * r.Z)
			local vl = math.sqrt(v.X * v.X + v.Z * v.Z)
			if rl < 1e-6 or vl < 1e-6 then
				continue
			end
			local rx, rz = r.X / rl, r.Z / rl
			local vx, vz = v.X / vl, v.Z / vl
			local hx = f.groesse.X / 2 + PFLASTER_RAND
			local hz = f.groesse.Z / 2 + PFLASTER_RAND
			local ex = math.abs(rx) * hx + math.abs(vx) * hz
			local ez = math.abs(rz) * hx + math.abs(vz) * hz
			table.insert(pflaster, {
				minX = p.X - ex,
				maxX = p.X + ex,
				minZ = p.Z - ez,
				maxZ = p.Z + ez,
				px = p.X,
				pz = p.Z,
				rx = rx,
				rz = rz,
				vx = vx,
				vz = vz,
				hx = hx,
				hz = hz,
			})
		elseif
			typeof(f.x0) == "number"
			and typeof(f.x1) == "number"
			and typeof(f.z0) == "number"
			and typeof(f.z1) == "number"
		then
			local minX, maxX = math.min(f.x0, f.x1) - PFLASTER_RAND, math.max(f.x0, f.x1) + PFLASTER_RAND
			local minZ, maxZ = math.min(f.z0, f.z1) - PFLASTER_RAND, math.max(f.z0, f.z1) + PFLASTER_RAND
			table.insert(pflaster, {
				minX = minX,
				maxX = maxX,
				minZ = minZ,
				maxZ = maxZ,
				px = (minX + maxX) / 2,
				pz = (minZ + maxZ) / 2,
				rx = 1,
				rz = 0,
				vx = 0,
				vz = 1,
				hx = (maxX - minX) / 2,
				hz = (maxZ - minZ) / 2,
			})
		end
	end
end

-- Flächen, die das Rechteck [x0, x1] x [z0, z1] berühren (einmal pro Stück abfragen)
local function pflasterImBereich(x0: number, z0: number, x1: number, z1: number)
	local treffer = {}
	for _, f in pflaster do
		if f.maxX >= x0 and f.minX <= x1 and f.maxZ >= z0 and f.minZ <= z1 then
			table.insert(treffer, f)
		end
	end
	return treffer
end

-- Liegt der Punkt (x, z) in einer der Flächen?
local function imPflaster(kandidaten, x: number, z: number): boolean
	for _, f in kandidaten do
		local dx, dz = x - f.px, z - f.pz
		if math.abs(dx * f.rx + dz * f.rz) <= f.hx and math.abs(dx * f.vx + dz * f.vz) <= f.hz then
			return true
		end
	end
	return false
end

local MAT_LUFT = M.Air
local MAT_WASSER = M.Water

----------------------------------------------------------------------
-- Kleine Helfer
----------------------------------------------------------------------

local function begrenze(v: number, a: number, b: number): number
	if v < a then
		return a
	elseif v > b then
		return b
	end
	return v
end

-- auf das 4er-Raster abrunden / aufrunden
local function rasterAb(v: number): number
	return math.floor(v / AUFLOESUNG) * AUFLOESUNG
end

local function rasterAuf(v: number): number
	return math.ceil(v / AUFLOESUNG) * AUFLOESUNG
end

-- kleinster / größter Abstand eines achsparallelen Rechtecks zur Stadtmitte
local function naechsterAbstand(x0: number, z0: number, x1: number, z1: number): number
	local dx = math.max(x0 - STADT_X, 0, STADT_X - x1)
	local dz = math.max(z0 - STADT_Z, 0, STADT_Z - z1)
	return math.sqrt(dx * dx + dz * dz)
end

local function weitesterAbstand(x0: number, z0: number, x1: number, z1: number): number
	local dx = math.max(math.abs(x0 - STADT_X), math.abs(x1 - STADT_X))
	local dz = math.max(math.abs(z0 - STADT_Z), math.abs(z1 - STADT_Z))
	return math.sqrt(dx * dx + dz * dz)
end

-- Wiesen: große Flecken aus Grass (hohes Gras) und LeafyGrass (kurz, sattgrün) im Wechsel
local function wieseMaterial(x: number, z: number): Enum.Material
	local n = math.noise(x / 46 + 0.31, z / 46 - 0.17, 7.7) + 0.35 * math.noise(x / 13, z / 13, 2.3)
	if n > 0.18 then
		return M.LeafyGrass
	end
	return M.Grass
end

-- Glibbwiese (Siedlung mit den Spieler-Häusern): kein hohes, wehendes Gras, nur die Grastextur (LeafyGrass).
-- Carstens Wunsch 2026-12-06. Rechteck der Zone plus Rand, damit auch die Böschung kurz bleibt.
local KURZRASEN = { x0 = -600 - 30, z0 = -440 - 30, x1 = -490 + 30, z1 = -290 + 30 }
local function imKurzrasen(x: number, z: number): boolean
	return x >= KURZRASEN.x0 and x <= KURZRASEN.x1 and z >= KURZRASEN.z0 and z <= KURZRASEN.z1
end

-- "Zuckerguss-Gipfel": Die Berge sind sehr steil, deshalb wäre oben fast alles Fels. Hoch oben
-- bekommen auch steile Hänge Schnee (wie Zuckerguss, der über die Gipfel läuft); die Grenze
-- wackelt mit etwas Rauschen, damit keine gerade Linie entsteht. Nicht am Vulkan.
local VULKAN = Weltkarte.Vulkan
local function zuckerguss(x: number, z: number, h: number, steigung: number, art: string): string
	if art ~= "Fels" and art ~= "Schnee" then
		return art
	end
	if VULKAN then
		local dx, dz = x - VULKAN.x, z - VULKAN.z
		if dx * dx + dz * dz < VULKAN.rFuss * VULKAN.rFuss then
			return art
		end
	end
	local hEff = h + 14 * math.noise(x / 37 + 0.5, z / 37 - 0.25, 4.4)
	if hEff > 245 then
		return if steigung < 2.4 then "Schnee" else art
	elseif hEff > 195 then
		local erlaubt = 1.0 + (hEff - 195) / 50 * 1.2
		return if steigung < erlaubt then "Schnee" else art
	end
	return art
end

-- leere 3D-Felder [x][y][z] anlegen
local function neuesFeld(nx: number, ny: number, nz: number, wert: any): { { { any } } }
	local feld = table.create(nx)
	for i = 1, nx do
		local ebene = table.create(ny)
		for j = 1, ny do
			ebene[j] = table.create(nz, wert)
		end
		feld[i] = ebene
	end
	return feld
end

----------------------------------------------------------------------
-- Meer bis zur Weltgrenze
----------------------------------------------------------------------

-- Teilt [von, bis] in höchstens `anzahl` gleich große Stücke, alle Grenzen auf dem 4er-Raster.
local function teileStrecke(von: number, bis: number, anzahl: number): { number }
	local grenzen = { von }
	for i = 1, anzahl - 1 do
		local g = rasterAb(von + (bis - von) * i / anzahl)
		if g > grenzen[#grenzen] and g < bis then
			table.insert(grenzen, g)
		end
	end
	table.insert(grenzen, bis)
	return grenzen
end

-- Kacheln (je höchstens ~512 x 512) für das Meer außerhalb des Stadt-Würfels
local function meerKacheln(): { { x0: number, z0: number, x1: number, z1: number } }
	local aussen = rasterAuf(GRENZE)
	local innen = STADT_MEER
	local achse = {}
	local function anfuegen(liste)
		for _, g in liste do
			if #achse == 0 or achse[#achse] ~= g then
				table.insert(achse, g)
			end
		end
	end
	local anzahlAussen = math.max(1, math.ceil((aussen - innen) / 512))
	local anzahlInnen = math.max(1, math.ceil((2 * innen) / 512))
	anfuegen(teileStrecke(-aussen, -innen, anzahlAussen))
	anfuegen(teileStrecke(-innen, innen, anzahlInnen))
	anfuegen(teileStrecke(innen, aussen, anzahlAussen))

	local kacheln = {}
	for i = 1, #achse - 1 do
		for k = 1, #achse - 1 do
			local x0, x1 = achse[i], achse[i + 1]
			local z0, z1 = achse[k], achse[k + 1]
			-- Kacheln ganz im Stadt-Würfel auslassen (dort ist das Meer schon da)
			local imWuerfel = x0 >= -innen and x1 <= innen and z0 >= -innen and z1 <= innen
			if not imWuerfel then
				table.insert(kacheln, { x0 = x0, z0 = z0, x1 = x1, z1 = z1 })
			end
		end
	end
	return kacheln
end

local function fuelleMeer(terrain: Terrain)
	local kacheln = meerKacheln()
	local scheibenStart = os.clock()
	for _, k in kacheln do
		local mx, mz = (k.x0 + k.x1) / 2, (k.z0 + k.z1) / 2
		local sx, sz = k.x1 - k.x0, k.z1 - k.z0
		local ok, fehler = pcall(function()
			-- Sandboden
			terrain:FillBlock(
				CFrame.new(mx, (SAND_UNTEN + MEER_GRUND) / 2, mz),
				Vector3.new(sx, MEER_GRUND - SAND_UNTEN, sz),
				M.Sand
			)
			-- Wasser darüber bis zum Meeresspiegel
			terrain:FillBlock(
				CFrame.new(mx, (MEER_GRUND + MEER_SPIEGEL) / 2, mz),
				Vector3.new(sx, MEER_SPIEGEL - MEER_GRUND, sz),
				MAT_WASSER
			)
		end)
		if not ok then
			warn("[Gelaende] Meer-Kachel fehlgeschlagen:", fehler)
		end
		if os.clock() - scheibenStart > FRAME_BUDGET then
			task.wait()
			scheibenStart = os.clock()
		end
	end
	return #kacheln
end

----------------------------------------------------------------------
-- Stücke planen
----------------------------------------------------------------------

-- Alle Stücke (64 x 64 Studs, an einem festen Raster ausgerichtet), die einen der Bereiche
-- berühren. Jedes Stück kommt nur einmal vor, auch wenn sich Bereiche überlappen. Sortiert nach
-- Abstand zur Stadt (nahe zuerst). Jeder Bereich bekommt ringsum ein Stück Zugabe: Knapp
-- außerhalb des Festland-Rechtecks steigt der Meeresboden noch über -24, ohne Zugabe bliebe dort
-- eine gerade Stufe unter Wasser. Reine Meer-Stücke der Zugabe werden ohnehin übersprungen.
local BEREICH_ZUGABE = STUECK
local function planeStuecke()
	local gesehen = {}
	local liste = {}
	for _, b in Weltkarte.GelaendeBereiche or {} do
		local bx0, bz0 = math.max(b.x0 - BEREICH_ZUGABE, -GRENZE), math.max(b.z0 - BEREICH_ZUGABE, -GRENZE)
		local bx1, bz1 = math.min(b.x1 + BEREICH_ZUGABE, GRENZE), math.min(b.z1 + BEREICH_ZUGABE, GRENZE)
		if bx1 > bx0 and bz1 > bz0 then
			for cx = math.floor(bx0 / STUECK), math.ceil(bx1 / STUECK) - 1 do
				for cz = math.floor(bz0 / STUECK), math.ceil(bz1 / STUECK) - 1 do
					local schluessel = (cx + 10000) * 100000 + (cz + 10000)
					if not gesehen[schluessel] then
						gesehen[schluessel] = true
						local x0, z0 = cx * STUECK, cz * STUECK
						local x1, z1 = x0 + STUECK, z0 + STUECK
						-- ganz in der Stadtinsel: nichts zu tun
						if weitesterAbstand(x0, z0, x1, z1) >= SCHUTZ then
							local mx, mz = x0 + STUECK / 2 - STADT_X, z0 + STUECK / 2 - STADT_Z
							table.insert(liste, {
								x0 = x0,
								z0 = z0,
								abstand = math.sqrt(mx * mx + mz * mz),
								-- berührt das Stück den Schutzkreis der Stadt?
								schutz = naechsterAbstand(x0, z0, x1, z1) < SCHUTZ,
							})
						end
					end
				end
			end
		end
	end
	table.sort(liste, function(a, b)
		if a.abstand ~= b.abstand then
			return a.abstand < b.abstand
		end
		if a.x0 ~= b.x0 then
			return a.x0 < b.x0
		end
		return a.z0 < b.z0
	end)
	return liste
end

----------------------------------------------------------------------
-- Ein Stück berechnen (Höhen, Wasser, Material je Spalte)
----------------------------------------------------------------------

local N = ZELLEN
local MIT_RAND = N + 2 -- Höhenraster mit einer Zelle Rand ringsum (für die Steigung)
local HALB = AUFLOESUNG / 2

-- Ist die Grasart eine, auf der Halme wachsen könnten? (dann unter Straßen ersetzen)
local function istGras(mat: Enum.Material): boolean
	return mat == M.Grass or mat == M.LeafyGrass
end

-- Rechnet für jede Spalte (4 x 4 Studs) des Stücks Bodenhöhe, Wasserspiegel und Materialien aus.
-- Liefert nil, wenn das Stück nichts zu tun hat (nur offenes Meer wie schon vorhanden).
local function berechneStueck(s)
	local x0, z0 = s.x0, s.z0

	-- 1) Höhen auf dem Raster, mit Rand
	local hoehen = table.create(MIT_RAND * MIT_RAND)
	-- tiefste Höhe samt Rand: Der Boden des Stücks muss tiefer liegen als jede Nachbarspalte
	-- (auch die der Nachbarstücke), sonst bleibt an steilen Hängen ein Loch unter der Kante.
	local minRand = math.huge
	for a = 0, N + 1 do
		local x = x0 + (a - 1) * AUFLOESUNG + HALB
		for b = 0, N + 1 do
			local z = z0 + (b - 1) * AUFLOESUNG + HALB
			local hr = Weltkarte.hoehe(x, z)
			hoehen[a * MIT_RAND + b + 1] = hr
			if hr < minRand then
				minRand = hr
			end
		end
	end

	-- 2) Jede Spalte des Stücks
	local spalten = N * N
	local d = {
		x0 = x0,
		z0 = z0,
		schutz = s.schutz,
		h = table.create(spalten, 0),
		w = table.create(spalten, KEIN_WASSER),
		matOben = table.create(spalten, MAT_LUFT),
		matUnter = table.create(spalten, MAT_LUFT),
		matTief = table.create(spalten, MAT_LUFT),
		grenzeOben = table.create(spalten, 0),
		grenzeUnter = table.create(spalten, 0),
		geschuetzt = table.create(spalten, false),
		anzahlGeschuetzt = 0,
	}
	local minB, maxB, maxW = math.huge, -math.huge, -math.huge
	local nurOffenesMeer = true
	local freieSpalten = 0
	-- gemeldete Pflasterflächen, die dieses Stück berühren (meist keine)
	local pflasterHier = pflasterImBereich(x0, z0, x0 + STUECK, z0 + STUECK)

	for i = 1, N do
		local x = x0 + (i - 1) * AUFLOESUNG + HALB
		for j = 1, N do
			local z = z0 + (j - 1) * AUFLOESUNG + HALB
			local idx = (i - 1) * N + j
			if s.schutz and naechsterAbstand(x - HALB, z - HALB, x + HALB, z + HALB) < SCHUTZ then
				-- Teil der Stadtinsel: diese Spalte bleibt, wie sie ist
				d.geschuetzt[idx] = true
				d.anzahlGeschuetzt += 1
			else
				freieSpalten += 1
				local h = hoehen[i * MIT_RAND + j + 1]
				local hW = hoehen[(i - 1) * MIT_RAND + j + 1]
				local hO = hoehen[(i + 1) * MIT_RAND + j + 1]
				local hN = hoehen[i * MIT_RAND + j]
				local hS = hoehen[i * MIT_RAND + j + 2]
				local gx = (hO - hW) / (2 * AUFLOESUNG)
				local gz = (hS - hN) / (2 * AUFLOESUNG)
				local steigung = math.sqrt(gx * gx + gz * gz)

				local art = zuckerguss(x, z, h, steigung, Weltkarte.bodenArt(x, z, h, steigung))
				local w = Weltkarte.wasserspiegel(x, z, h)

				local oben = MAT_OBEN[art] or M.Grass
				if art == "Wiese" then
					oben = wieseMaterial(x, z)
				end
				if oben == M.Grass and imKurzrasen(x, z) then
					oben = M.LeafyGrass
				end
				if istGras(oben) then
					-- Straßenbett: unter Fahrbahn, Gehweg und einem schmalen Rand kein Gras
					local strasse, abstand = Weltkarte.naechsteStrasse(x, z)
					if strasse and strasse.art ~= "Bruecke" and not strasse.nurKarte then
						local belag = (strasse.breite or 16) / 2
							+ (if strasse.gehweg then Weltkarte.STRASSE.gehwegBreite else 0)
						if abstand <= belag + 1.5 then
							oben = MAT_STRASSENBETT
						end
					end
					-- gemeldete Pflasterflächen der Orte (Einfahrten, Wege, Höfe)
					if #pflasterHier > 0 and istGras(oben) and imPflaster(pflasterHier, x, z) then
						oben = MAT_STRASSENBETT
					end
				end

				d.h[idx] = h
				d.matOben[idx] = oben
				d.matUnter[idx] = MAT_UNTER[art] or M.Ground
				d.matTief[idx] = MAT_TIEF[art] or M.Rock
				-- Oberflächen-Material reicht bis unter die tiefste Nachbarhöhe, damit auch
				-- Böschungen damit bedeckt sind; darunter Unterschicht, dann Fels.
				local tiefste = math.min(h, hW, hO, hN, hS)
				d.grenzeOben[idx] = tiefste - OBERSCHICHT
				d.grenzeUnter[idx] = tiefste - OBERSCHICHT - UNTERSCHICHT

				if h < minB then
					minB = h
				end
				if h > maxB then
					maxB = h
				end
				if w then
					d.w[idx] = w
					if w > maxW then
						maxW = w
					end
				end
				if h > MEER_GRUND + 0.5 or w ~= MEER_SPIEGEL then
					nurOffenesMeer = false
				end
			end
		end
	end

	if freieSpalten == 0 then
		return nil, "Stadt"
	end
	if nurOffenesMeer then
		-- sieht schon genau so aus (Sandboden auf -24, Wasser bis 0)
		return nil, "Meer"
	end

	-- Hohlräume (Bergwerk, Weltkarte.Hohlraeume): je Spalte die Höhen merken, die leer bleiben.
	-- Nur Stücke, die eine Hohlraum-Kiste berühren, bekommen d.hohl; alle anderen bleiben wie vorher.
	-- Naturhöhlen (Eintrag mit form) bekommen keine Spannen: fuelleSpalte rechnet dort die Füllung je Zelle
	-- aus dem Abstandsfeld (d.hohlForm).
	local tiefster = math.min(minB, minRand)
	for _, k in Weltkarte.Hohlraeume or {} do
		if k.x1 > x0 and k.x0 < x0 + STUECK and k.z1 > z0 and k.z0 < z0 + STUECK and k.form then
			d.hohlForm = d.hohlForm or {}
			table.insert(d.hohlForm, k)
			tiefster = math.min(tiefster, k.y0 - 8)
		elseif k.x1 > x0 and k.x0 < x0 + STUECK and k.z1 > z0 and k.z0 < z0 + STUECK then
			d.hohl = d.hohl or {}
			for i = 1, N do
				local x = x0 + (i - 1) * AUFLOESUNG + HALB
				if x > k.x0 and x < k.x1 then
					for j = 1, N do
						local z = z0 + (j - 1) * AUFLOESUNG + HALB
						if z > k.z0 and z < k.z1 then
							local idx = (i - 1) * N + j
							d.hohl[idx] = d.hohl[idx] or {}
							table.insert(d.hohl[idx], { k.y0, k.y1 })
						end
					end
				end
			end
			-- unter dem Boden des Hohlraums soll noch Fels liegen
			tiefster = math.min(tiefster, k.y0 - 8)
		end
	end

	-- 3) Höhenbereich nur so groß wie nötig (auf 4 gerastert), unten mit 8 Studs Abstand zur
	-- tiefsten Stelle des Stücks und seiner Nachbarspalten (und unter einem Hohlraum)
	local unten = rasterAb(tiefster - 8)
	if tiefster < 40 then
		-- bis zum alten Meeresboden hinunter, damit unter dem Land kein altes Meerwasser bleibt
		unten = math.min(unten, MEER_GRUND)
	end
	local oben = rasterAuf(math.max(maxB, maxW) + 4)
	if oben <= unten then
		oben = unten + AUFLOESUNG
	end
	d.unten = unten
	d.oben = oben
	return d, nil
end

----------------------------------------------------------------------
-- Ein Stück schreiben (Voxel-Felder füllen, Stadtinsel schützen)
----------------------------------------------------------------------

local MIN_FUELLUNG = 0.02 -- weniger Füllung zählt als leer (vermeidet Krümel)
local KANAELE = { "SolidMaterial", "SolidOccupancy", "LiquidOccupancy" }

-- Roblox zeichnet die Oberfläche der obersten Zelle bei Unterkante + 2 + 4 * Füllung, nicht bei
-- Unterkante + 4 * Füllung: Die Füllung sitzt mittig in der Zelle (so schreiben es auch FillBlock und
-- FillCylinder). Ohne diesen Ausgleich lag das ganze Festland 2 Studs zu hoch, Wege, Höfe und
-- Fahrzeuge steckten im Boden (gemessen auch hier: Gabelstapler in den Wabbel-Werken bis 13,0 statt 11).
-- Darum zählt eine Spalte erst ab einer halben Zelle über ihrer Unterkante als gefüllt.
local HALBE_ZELLE = AUFLOESUNG / 2

-- Füllung einer Zelle mit Unterkante yb, damit Roblox die Oberfläche genau auf Höhe `oberkante` zeichnet
local function fuellungBis(oberkante: number, yb: number): number
	local f = begrenze((oberkante - HALBE_ZELLE - yb) / AUFLOESUNG, 0, 1)
	return if f < MIN_FUELLUNG then 0 else f
end

-- Größte Komponente der Wandnormalen (1 = Boden oder senkrechte Wand, 0,58 = schräg zu allen Achsen). Roblox
-- legt die Fläche entlang der Achsen zwischen die Zellen; entlang der dominanten Achse liegt sie s / m von der
-- Zellmitte weg (s = senkrechter Abstand), darum Füllung s / (4 m) statt s / 4.
local function formAchse(form, x: number, y: number, z: number): number
	local e = 0.25
	local A = Weltkarte.formAbstand
	local gx = A(form, x + e, y, z) - A(form, x - e, y, z)
	local gy = A(form, x, y + e, z) - A(form, x, y - e, z)
	local gz = A(form, x, y, z + e) - A(form, x, y, z - e)
	local g = math.sqrt(gx * gx + gy * gy + gz * gz)
	if g < 1e-6 then
		return 1
	end
	return math.max(math.abs(gx), math.abs(gy), math.abs(gz)) / g
end

-- "kanaele": Terrain:WriteVoxelChannels (Wasser auch in Uferzellen mit etwas Boden)
-- "alt":     Terrain:WriteVoxels (Rückfall, Wasser nur in Zellen mit mehr Wasser als Boden)
local modus = "kanaele"
local kanaeleBestaetigt = false -- hat WriteVoxelChannels schon einmal geklappt?

-- Füllt die Zellen einer Spalte (i, j) in die Felder. `alt` = Rückfall-Format.
-- Bei "kanaele": feldA = SolidMaterial, feldB = SolidOccupancy, feldC = LiquidOccupancy.
-- Bei "alt":     feldA = Materialien,   feldB = Füllung,        feldC = nil.
local function fuelleSpalte(d, idx: number, i: number, j: number, ny: number, feldA, feldB, feldC, alt: boolean)
	local h = d.h[idx]
	local w = d.w[idx]
	local oben = d.matOben[idx]
	local unter = d.matUnter[idx]
	local tief = d.matTief[idx]
	local grenzeOben = d.grenzeOben[idx]
	local grenzeUnter = d.grenzeUnter[idx]
	local hoechste = math.max(h, w)
	local unten = d.unten
	for yi = 1, ny do
		local yb = unten + (yi - 1) * AUFLOESUNG -- Unterkante der Zelle
		if yb >= hoechste then
			break -- darüber nur noch Luft (ist schon so vorbelegt)
		end
		-- Hohlraum (Bergwerk): Zellen, deren Mitte in einer Kiste liegt, bleiben Luft
		local spannen = d.hohl and d.hohl[idx]
		if spannen then
			local mitte = yb + HALBE_ZELLE
			local leer = false
			for _, sp in spannen do
				if mitte > sp[1] and mitte < sp[2] then
					leer = true
					break
				end
			end
			if leer then
				continue -- Luft (die Felder sind mit Luft vorbelegt)
			end
		end
		local yt = yb + AUFLOESUNG -- Oberkante der Zelle
		local fest = fuellungBis(h, yb)
		-- Naturhöhle: Fels-Anteil aus dem Abstandsfeld, Roblox zeichnet die Wand dann bei Abstand 0
		local rinde = false
		local formen = d.hohlForm
		if formen then
			local mitte = yb + HALBE_ZELLE
			local x = d.x0 + (i - 1) * AUFLOESUNG + HALB
			local z = d.z0 + (j - 1) * AUFLOESUNG + HALB
			for _, k in formen do
				-- früher Ausstieg: nur Zellen im Grundriss und höchstens 8 Studs unter oder über der Kiste
				if x > k.x0 and x < k.x1 and z > k.z0 and z < k.z1 and mitte > k.y0 - 8 and mitte < k.y1 + 8 then
					local s = Weltkarte.formAbstand(k.form, x, mitte, z)
					if s < 6 then
						rinde = true -- Höhlenwand: eigenes Material, 6 Studs tief
						if s < 4 then
							local f = begrenze(s / (AUFLOESUNG * formAchse(k.form, x, mitte, z)), 0, 1)
							fest = math.min(fest, if f < MIN_FUELLUNG then 0 else f)
						end
					end
				end
			end
		end
		-- Wasser zeichnet Roblox ohne den halben Zellen-Versatz des Bodens (Oberfläche bei Unterkante +
		-- 4 * Füllung). Mit fuellungBis lag jedes Wasser 2 Studs unter dem Spiegel: Boot und Seerosen im
		-- Teich schwebten, im Bach blieb kaum Wasser übrig (in Studio gesehen, 2026-12-05).
		local fluessig = 0
		if w > yb then
			fluessig = begrenze((w - yb) / AUFLOESUNG, 0, 1)
			if fluessig < MIN_FUELLUNG then
				fluessig = 0
			end
		end
		local mat = MAT_LUFT
		if fest > 0 then
			-- Die Schichten richten sich nach der gezeichneten Höhe (eine halbe Zelle über der Füllung),
			-- damit unter der Oberfläche weiter genug Oberflächen-Material liegt
			local ytSicht = yt + HALBE_ZELLE
			if rinde then
				mat = MAT_RINDE
			elseif ytSicht > grenzeOben then
				mat = oben
			elseif ytSicht > grenzeUnter then
				mat = unter
			else
				mat = tief
			end
		end
		if alt then
			-- Hier hat eine Zelle nur ein Material. Wasser bekommt sie, wenn sie die oberste
			-- Wasserzelle ist (sonst fehlte hier das Wasser ganz) oder mehr Wasser als Boden enthält;
			-- tiefer liegende Bodenzellen bleiben sonst Boden (das Wasser darüber deckt sie ab).
			local wasserDarueber = w - yt >= MIN_FUELLUNG * AUFLOESUNG
			if fluessig > fest and (fluessig - fest > fest or not wasserDarueber) then
				-- Uferzelle: lieber Wasser als ein dünner Bodenrest
				feldA[i][yi][j] = MAT_WASSER
				feldB[i][yi][j] = fluessig
			elseif fest > 0 then
				feldA[i][yi][j] = mat
				feldB[i][yi][j] = fest
			end
		else
			if fest > 0 then
				feldA[i][yi][j] = mat
				feldB[i][yi][j] = fest
			end
			if fluessig > 0 and fest < 1 then
				feldC[i][yi][j] = fluessig
			end
		end
	end
end

-- Passt ein gelesenes Feld [x][y][z] in der Größe?
local function feldPasst(feld, nx: number, ny: number, nz: number): boolean
	if type(feld) ~= "table" or #feld ~= nx then
		return false
	end
	local ebene = feld[1]
	if type(ebene) ~= "table" or #ebene ~= ny then
		return false
	end
	local reihe = ebene[1]
	return type(reihe) == "table" and #reihe == nz
end

-- Übernimmt geschützte Spalten (Stadtinsel) unverändert aus dem gelesenen Bestand.
local function kopiereGeschuetzte(d, ny: number, ziele, quellen)
	for i = 1, N do
		for j = 1, N do
			if d.geschuetzt[(i - 1) * N + j] then
				for k, ziel in ziele do
					local quelle = quellen[k]
					for yi = 1, ny do
						ziel[i][yi][j] = quelle[i][yi][j]
					end
				end
			end
		end
	end
end

-- Schreibt mit WriteVoxelChannels. Liefert true, oder false + Grund (dann Rückfall nötig).
local function schreibeMitKanaelen(terrain: Terrain, region: Region3, d, ny: number): (boolean, string?)
	local material = neuesFeld(N, ny, N, MAT_LUFT)
	local fest = neuesFeld(N, ny, N, 0)
	local fluessig = neuesFeld(N, ny, N, 0)
	if d.anzahlGeschuetzt > 0 then
		local ok, bestand = pcall(function()
			return terrain:ReadVoxelChannels(region, AUFLOESUNG, KANAELE)
		end)
		if
			not ok
			or type(bestand) ~= "table"
			or not feldPasst(bestand.SolidMaterial, N, ny, N)
			or not feldPasst(bestand.SolidOccupancy, N, ny, N)
			or not feldPasst(bestand.LiquidOccupancy, N, ny, N)
		then
			return false, "ReadVoxelChannels: " .. tostring(if ok then "unerwartetes Format" else bestand)
		end
		kopiereGeschuetzte(
			d,
			ny,
			{ material, fest, fluessig },
			{ bestand.SolidMaterial, bestand.SolidOccupancy, bestand.LiquidOccupancy }
		)
	end
	for i = 1, N do
		for j = 1, N do
			local idx = (i - 1) * N + j
			if not d.geschuetzt[idx] then
				fuelleSpalte(d, idx, i, j, ny, material, fest, fluessig, false)
			end
		end
	end
	local ok, fehler = pcall(function()
		terrain:WriteVoxelChannels(region, AUFLOESUNG, {
			SolidMaterial = material,
			SolidOccupancy = fest,
			LiquidOccupancy = fluessig,
		})
	end)
	if not ok then
		return false, "WriteVoxelChannels: " .. tostring(fehler)
	end
	return true, nil
end

-- Rückfall mit ReadVoxels/WriteVoxels. Liefert true oder false + Grund.
local function schreibeAlt(terrain: Terrain, region: Region3, d, ny: number): (boolean, string?)
	local materialien = neuesFeld(N, ny, N, MAT_LUFT)
	local fuellung = neuesFeld(N, ny, N, 0)
	if d.anzahlGeschuetzt > 0 then
		local ok, altM, altF = pcall(function()
			return terrain:ReadVoxels(region, AUFLOESUNG)
		end)
		if not ok or not feldPasst(altM, N, ny, N) or not feldPasst(altF, N, ny, N) then
			-- Bestand nicht lesbar: lieber gar nicht schreiben, die Stadt geht vor
			return false, "ReadVoxels: " .. tostring(if ok then "unerwartetes Format" else altM)
		end
		kopiereGeschuetzte(d, ny, { materialien, fuellung }, { altM, altF })
	end
	for i = 1, N do
		for j = 1, N do
			local idx = (i - 1) * N + j
			if not d.geschuetzt[idx] then
				fuelleSpalte(d, idx, i, j, ny, materialien, fuellung, nil, true)
			end
		end
	end
	local ok, fehler = pcall(function()
		terrain:WriteVoxels(region, AUFLOESUNG, materialien, fuellung)
	end)
	if not ok then
		return false, "WriteVoxels: " .. tostring(fehler)
	end
	return true, nil
end

local function schreibeStueck(terrain: Terrain, d): (boolean, string?)
	local region = Region3.new(Vector3.new(d.x0, d.unten, d.z0), Vector3.new(d.x0 + STUECK, d.oben, d.z0 + STUECK))
		:ExpandToGrid(AUFLOESUNG)
	local ny = (d.oben - d.unten) // AUFLOESUNG

	if modus == "kanaele" then
		local ok, grund = schreibeMitKanaelen(terrain, region, d, ny)
		if ok then
			kanaeleBestaetigt = true
			return true, nil
		end
		if not kanaeleBestaetigt then
			-- Kanäle gehen hier gar nicht: ab jetzt immer der Rückfall
			modus = "alt"
			warn("[Gelaende] Voxel-Kanäle nicht verfügbar, nutze WriteVoxels:", grund)
		end
		-- sonst nur dieses Stück per Rückfall versuchen
	end
	return schreibeAlt(terrain, region, d, ny)
end

----------------------------------------------------------------------
-- Öffentliche Funktionen
----------------------------------------------------------------------

local zustand = "neu" -- "neu", "laeuft", "fertig"
local plan: { { x0: number, z0: number } }? = nil -- alle Stücke in Bau-Reihenfolge (sobald geplant)
local erledigt = 0 -- so viele Stücke aus plan sind schon bearbeitet

function Gelaende.fertig(): boolean
	return zustand == "fertig"
end

-- Wartet, bis das Gelände fertig ist. Ohne timeout unbegrenzt.
function Gelaende.warten(timeout: number?): boolean
	local gewartet = 0
	while zustand ~= "fertig" do
		if timeout and gewartet >= timeout then
			return false
		end
		local dt = task.wait(0.25)
		gewartet += (if type(dt) == "number" then dt else 0.25)
	end
	return true
end

-- Wartet, bis alle Stücke über dem Rechteck (x0 .. x1, z0 .. z1) bearbeitet sind (oder alles fertig ist).
function Gelaende.wartenBereich(x0: number, z0: number, x1: number, z1: number, timeout: number?): boolean
	local gewartet = 0
	local letztes: number? = nil -- Nummer des letzten Stücks im Rechteck (Bau-Reihenfolge)
	while zustand ~= "fertig" do
		local p = plan
		if p and not letztes then
			letztes = 0
			for i, st in p do
				if st.x0 < x1 and st.x0 + STUECK > x0 and st.z0 < z1 and st.z0 + STUECK > z0 then
					letztes = i
				end
			end
		end
		if letztes and erledigt >= letztes then
			return true
		end
		if timeout and gewartet >= timeout then
			return false
		end
		local dt = task.wait(0.25)
		gewartet += (if type(dt) == "number" then dt else 0.25)
	end
	return true
end

local function baueAlles()
	local wandStart = os.clock()
	local terrain = game:GetService("Workspace").Terrain

	-- 1) Meer bis zur Weltgrenze
	local kacheln = fuelleMeer(terrain)
	print(string.format("[Gelaende] Meer bis zur Grenze gefüllt (%d Kacheln)", kacheln))

	-- 2) Höhenfeld in Stücken, nahe zuerst
	local stuecke = planeStuecke()
	plan = stuecke
	local gesamt = #stuecke
	print(string.format("[Gelaende] %d Stücke zu prüfen ...", gesamt))
	local geschrieben, uebersprungen, fehler = 0, 0, 0
	local rechenZeit = 0
	local naechsteMeldung = 10
	local scheibenStart = os.clock()

	for n, s in stuecke do
		local t0 = os.clock()
		local ok, d = pcall(berechneStueck, s)
		local hatGeschrieben = false
		if not ok then
			fehler += 1
			warn("[Gelaende] Stück", s.x0, s.z0, "Rechenfehler:", d)
		elseif d == nil then
			uebersprungen += 1
		else
			local ok2, erfolg, fehlerText = pcall(schreibeStueck, terrain, d)
			if ok2 and erfolg then
				geschrieben += 1
				hatGeschrieben = true
			else
				fehler += 1
				warn("[Gelaende] Stück", s.x0, s.z0, "nicht geschrieben:", if ok2 then fehlerText else erfolg)
			end
		end
		rechenZeit += os.clock() - t0
		erledigt = n

		-- Fortschritt etwa alle 10 %
		local prozent = math.floor(n / gesamt * 100)
		if prozent >= naechsteMeldung then
			print(string.format("[Gelaende] %d %% (%d/%d Stücke, %.1f s)", prozent, n, gesamt, os.clock() - wandStart))
			naechsteMeldung = (prozent // 10 + 1) * 10
		end

		-- Nach jedem geschriebenen Stück eine Pause (ein Frame), sonst nach Zeitbudget
		if hatGeschrieben or os.clock() - scheibenStart > FRAME_BUDGET then
			task.wait()
			scheibenStart = os.clock()
		end
	end

	-- 3) Hohes, wehendes Gras auf Grass-Material
	local okDeko = pcall(function()
		game:GetService("Workspace").Terrain.Decoration = true
	end)
	if not okDeko then
		warn("[Gelaende] Terrain.Decoration ließ sich nicht setzen (bitte in Studio einschalten)")
	end

	print(
		string.format(
			"[Gelaende] fertig: %d Stücke geschrieben, %d übersprungen, %d Fehler, Modus %s, "
				.. "Rechenzeit %.1f s, Gesamtdauer %.1f s",
			geschrieben,
			uebersprungen,
			fehler,
			modus,
			rechenZeit,
			os.clock() - wandStart
		)
	)
end

-- Baut das ganze Gelände. Wartet zwischendurch; mit task.spawn(Gelaende.bauen) starten.
-- Ein zweiter Aufruf baut nicht noch einmal, sondern wartet nur, bis das Gelände fertig ist.
function Gelaende.bauen()
	if zustand ~= "neu" then
		Gelaende.warten()
		return
	end
	zustand = "laeuft"
	local ok, fehler = pcall(baueAlles)
	if not ok then
		warn("[Gelaende] Abbruch:", fehler)
	end
	zustand = "fertig"
end

return Gelaende
