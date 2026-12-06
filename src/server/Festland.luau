-- Festland: baut alles rund um die Stadtinsel.
--
-- Läuft im Hintergrund, damit der Server schnell startet. Reihenfolge:
--   1. Straßen und Brücken (Strassen.luau, nach dem Bauplan src/shared/Weltkarte.luau)
--   2. Die Orte (src/server/Zonen/*.luau): Wackelhausen, Puddingvulkan, Wackelwald,
--      Wabbel-Werke, Beerenhof, Perlenbucht, die drei Inseln und die Glibbwiese (Grundstücke der Spieler)
--   3. Gelände (Gelaende.luau): entsteht danach Stück für Stück, nahe Stücke zuerst
--   4. Parkende Autos auf den Parkplätzen der Orte (Fahrzeugmodelle.luau)
--   5. Meldung an den Aufrufer: Briefkästen für den Kurier-Job, Wegpunkte für Bewohner
--   6. Natur (Bäume, Büsche, Blumen, Felsen) auf dem Festland und den Inseln
--
-- Jeder Schritt läuft für sich in pcall: Geht ein Ort schief, entsteht der Rest trotzdem.
--
-- API:
--   Festland.starte(welt, fertig?)       startet den Bau im Hintergrund (kehrt sofort zurück).
--                                        fertig(ergebnis) wird aufgerufen, sobald Straßen, Orte und
--                                        Autos stehen (die Natur und das Gelände wachsen danach weiter).
--   Festland.warteAufGelaende(sekunden?) wartet, bis das Gelände fertig ist (true) oder die Zeit
--                                        um ist (false). Bewohner erst danach losschicken, sonst
--                                        laufen sie über Stellen, an denen noch kein Boden ist.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Festland = {}

export type Hindernis = { x: number, z: number, r: number }

export type Ergebnis = {
	Ordner: Folder,
	Briefkaesten: { BasePart },
	Wegpunkte: { [string]: { Vector3 } }, -- je Ort (Name wie in ORTE), dazu Strassen (Gehwege)
	Hindernisse: { Hindernis },
	Bewohnergruppen: { { name: string, punkte: { Vector3 }, anzahl: number } },
}

-- Die Orte in Bau-Reihenfolge (Name = Dateiname in src/server/Zonen)
local ORTE = {
	"Wackelhausen",
	"Puddingvulkan",
	"Bergwerk",
	"Wackelwald",
	"Holzlager",
	"WabbelWerke",
	"Beerenhof",
	"Perlenbucht",
	"Inseln",
	"Rennstrecke",
	"Glibbwiese",
}

-- So viele Bewohner gehen in diesen Orten spazieren (die Stadt hat ihre eigenen)
local BEWOHNER = { Wackelhausen = 6, Perlenbucht = 4, Wackelwald = 3 }
local MIN_WEGPUNKTE = 6 -- weniger Wegpunkte: keine Bewohner-Gruppe
-- Gehweg-Punkt so nah an einem Punkt des Orts: entfällt, dort hat der Ort schon einen Weg (doppelte
-- Punkte brächten nur zusätzliche schräge Verbindungen knapp an Zaunpfosten und Briefkästen vorbei)
local GEHWEG_ABSTAND = 16

local gestartet = false
local gelaendeModul: any = nil -- wird beim Bau geladen (für warteAufGelaende)

----------------------------------------------------------------------
-- Helfer
----------------------------------------------------------------------

local function melde(text: string)
	warn("[Festland] " .. text)
end

-- Lädt ein Modul vorsichtig: fehlt es oder hat es einen Fehler, gibt es nil und eine Warnung.
local function lade(name: string, eltern: Instance?): any
	local ort = eltern or script.Parent
	local modul = ort and ort:FindFirstChild(name)
	if not modul or not modul:IsA("ModuleScript") then
		melde("Modul " .. name .. " fehlt")
		return nil
	end
	local ok, ergebnis = pcall(require, modul)
	if not ok then
		melde("Modul " .. name .. " konnte nicht geladen werden: " .. tostring(ergebnis))
		return nil
	end
	return ergebnis
end

-- Hängt alle gültigen Einträge einer Liste an eine andere an
local function haengeAn(ziel: { any }, quelle: any, pruefe: (any) -> boolean)
	if typeof(quelle) ~= "table" then
		return
	end
	for _, eintrag in quelle do
		if pruefe(eintrag) then
			table.insert(ziel, eintrag)
		end
	end
end

local function istBriefkasten(e: any): boolean
	return typeof(e) == "Instance" and e:IsA("BasePart")
end

local function istPunkt(e: any): boolean
	return typeof(e) == "Vector3" and e.X == e.X and e.Y == e.Y and e.Z == e.Z -- kein NaN
end

local function istHindernis(e: any): boolean
	return typeof(e) == "table"
		and typeof(e.x) == "number"
		and typeof(e.z) == "number"
		and typeof(e.r) == "number"
		and e.r > 0
end

local function istParkplatz(e: any): boolean
	return typeof(e) == "table" and typeof(e.cf) == "CFrame"
end

-- Die Gehweg-Punkte der Straßen, die in den Bauflächen eines Orts liegen (Weltkarte.Zonen).
-- Erst über die Gehwege kommen die Bewohner von Haus zu Haus: Hecken und Zäune trennen die
-- Grundstücke. Punkte näher als GEHWEG_ABSTAND an einem Punkt des Orts entfallen.
local function gehwegPunkteIn(Weltkarte: any, name: string, gehweg: { Vector3 }, vorhanden: { Vector3 }): { Vector3 }
	local dazu = {}
	local zone = Weltkarte and typeof(Weltkarte.zone) == "function" and Weltkarte.zone(name)
	local flaechen = if typeof(zone) == "table" and typeof(zone.bauflaechen) == "table" then zone.bauflaechen else {}
	for _, p in gehweg do
		for _, b in flaechen do
			if typeof(b) == "table" and p.X >= b.x0 and p.X <= b.x1 and p.Z >= b.z0 and p.Z <= b.z1 then
				local frei = true
				for _, q in vorhanden do
					local dx, dz = q.X - p.X, q.Z - p.Z
					if dx * dx + dz * dz < GEHWEG_ABSTAND * GEHWEG_ABSTAND then
						frei = false
						break
					end
				end
				if frei then
					table.insert(dazu, p)
				end
				break
			end
		end
	end
	return dazu
end

----------------------------------------------------------------------
-- Parkende Autos
----------------------------------------------------------------------

local function baueAutos(ordner: Folder, parkplaetze: { any }, hindernisse: { Hindernis }): number
	if #parkplaetze == 0 then
		return 0
	end
	local Fahrzeugmodelle = lade("Fahrzeugmodelle", ReplicatedStorage:FindFirstChild("Shared"))
	if not Fahrzeugmodelle or typeof(Fahrzeugmodelle.bauen) ~= "function" then
		return 0
	end
	local arten = if typeof(Fahrzeugmodelle.ARTEN) == "table" then Fahrzeugmodelle.ARTEN else {}

	local autos = Instance.new("Folder")
	autos.Name = "ParkendeAutos"
	autos.Parent = ordner

	local anzahl = 0
	for i, p in parkplaetze do
		local art = if typeof(p.art) == "string" and table.find(arten, p.art) then p.art else "Kleinwagen"
		local ok, fehler = pcall(Fahrzeugmodelle.bauen, art, nil, p.cf, autos)
		if ok then
			anzahl += 1
			-- Platz des Autos für die Natur sperren
			local radius = 6
			if typeof(Fahrzeugmodelle.groesse) == "function" then
				local okG, g = pcall(Fahrzeugmodelle.groesse, art)
				if okG and typeof(g) == "Vector3" then
					radius = math.max(g.X, g.Z) / 2 + 1
				end
			end
			table.insert(hindernisse, { x = p.cf.Position.X, z = p.cf.Position.Z, r = radius })
		else
			melde("Auto " .. art .. " konnte nicht gebaut werden: " .. tostring(fehler))
		end
		if i % 8 == 0 then
			task.wait()
		end
	end
	return anzahl
end

----------------------------------------------------------------------
-- Der ganze Bau (läuft in einem eigenen Thread)
----------------------------------------------------------------------

local function baue(welt: any, fertig: ((Ergebnis) -> ())?)
	local start = os.clock()

	local eltern: Instance = (typeof(welt) == "table" and typeof(welt.Ordner) == "Instance" and welt.Ordner)
		or Workspace:FindFirstChild("Welt")
		or Workspace
	local ordner = Instance.new("Folder")
	ordner.Name = "Festland"
	ordner.Parent = eltern

	local ergebnis: Ergebnis = {
		Ordner = ordner,
		Briefkaesten = {},
		Wegpunkte = {},
		Hindernisse = {},
		Bewohnergruppen = {},
	}
	local parkplaetze = {}
	local pflaster = {}
	local gehweg = {} -- Wegpunkte auf den Gehwegen der Straßen

	-- 1. Straßen und Brücken
	local Strassen = lade("Strassen")
	if Strassen and typeof(Strassen.bauen) == "function" then
		local ok, r = pcall(Strassen.bauen, ordner)
		if ok and typeof(r) == "table" then
			haengeAn(gehweg, r.Wegpunkte, istPunkt)
		elseif not ok then
			melde("Straßen: " .. tostring(r))
		end
	end
	ergebnis.Wegpunkte.Strassen = gehweg
	task.wait()

	-- 2. Die Orte
	local zonen = script.Parent:FindFirstChild("Zonen")
	if not zonen then
		melde("Ordner Zonen fehlt: keine Orte auf dem Festland")
	end
	for _, name in ORTE do
		local Zone = zonen and lade(name, zonen)
		if Zone and typeof(Zone.bauen) == "function" then
			local ok, r = pcall(Zone.bauen, ordner)
			if ok and typeof(r) == "table" then
				haengeAn(ergebnis.Briefkaesten, r.Briefkaesten, istBriefkasten)
				haengeAn(ergebnis.Hindernisse, r.Hindernisse, istHindernis)
				haengeAn(parkplaetze, r.Parkplaetze, istParkplatz)
				if typeof(r.Pflaster) == "table" then
					for _, f in r.Pflaster do
						table.insert(pflaster, f)
					end
				end
				local punkte = {}
				haengeAn(punkte, r.Wegpunkte, istPunkt)
				ergebnis.Wegpunkte[name] = punkte
			elseif not ok then
				melde("Ort " .. name .. ": " .. tostring(r))
			end
		end
		task.wait()
	end

	-- 3. Gelände: Erde unter den Pflasterflächen, dann Stück für Stück bauen
	local Gelaende = lade("Gelaende")
	gelaendeModul = Gelaende
	if Gelaende then
		if typeof(Gelaende.pflasterHinzufuegen) == "function" then
			local ok, fehler = pcall(Gelaende.pflasterHinzufuegen, pflaster)
			if not ok then
				melde("Pflasterflächen: " .. tostring(fehler))
			end
		end
		if typeof(Gelaende.bauen) == "function" then
			task.spawn(Gelaende.bauen)
		end
	end

	-- 4. Parkende Autos
	local autos = baueAutos(ordner, parkplaetze, ergebnis.Hindernisse)

	-- 5. Bewohner-Gruppen (Wege des Orts und die Gehwege in seinen Bauflächen) und Meldung an den Aufrufer
	local Weltkarte = if #gehweg > 0 then lade("Weltkarte", ReplicatedStorage:FindFirstChild("Shared")) else nil
	for _, name in ORTE do
		local anzahl = BEWOHNER[name]
		local eigene = ergebnis.Wegpunkte[name]
		if anzahl and eigene then
			local punkte = table.clone(eigene)
			local ok, dazu = pcall(gehwegPunkteIn, Weltkarte, name, gehweg, eigene)
			if ok then
				table.move(dazu, 1, #dazu, #punkte + 1, punkte)
			else
				melde("Gehweg-Punkte für " .. name .. ": " .. tostring(dazu))
			end
			if #punkte >= MIN_WEGPUNKTE then
				table.insert(ergebnis.Bewohnergruppen, { name = name, punkte = punkte, anzahl = anzahl })
			end
		end
	end
	print(
		string.format(
			"[Festland] Straßen und Orte stehen nach %.1f s: %d Briefkästen, %d Autos, %d Hindernisse",
			os.clock() - start,
			#ergebnis.Briefkaesten,
			autos,
			#ergebnis.Hindernisse
		)
	)
	if fertig then
		local ok, fehler = pcall(fertig, ergebnis)
		if not ok then
			melde("Meldung an den Aufrufer: " .. tostring(fehler))
		end
	end

	-- 6. Natur auf dem Festland und den Inseln (wartet zwischendurch selbst)
	local Natur = lade("Natur")
	if Natur and typeof(Natur.festland) == "function" then
		local ok, r = pcall(Natur.festland, ordner, ergebnis.Hindernisse)
		if not ok then
			melde("Natur: " .. tostring(r))
		end
	end
	print(string.format("[Festland] fertig nach %.1f s", os.clock() - start))
end

-- Wartet, bis das Gelände des Festlands fertig ist. Ohne Gelände-Modul gibt es nichts zu warten.
function Festland.warteAufGelaende(sekunden: number?): boolean
	local Gelaende = gelaendeModul
	if not Gelaende or typeof(Gelaende.warten) ~= "function" then
		return true
	end
	local ok, fertig = pcall(Gelaende.warten, sekunden)
	return ok and fertig == true
end

-- Startet den Bau im Hintergrund. Ein zweiter Aufruf tut nichts.
function Festland.starte(welt: any, fertig: ((Ergebnis) -> ())?)
	if gestartet then
		return
	end
	gestartet = true
	task.spawn(function()
		local ok, fehler = pcall(baue, welt, fertig)
		if not ok then
			melde("Abbruch: " .. tostring(fehler))
		end
	end)
end

return Festland
