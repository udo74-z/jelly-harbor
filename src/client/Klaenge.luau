-- Klänge: alle kleinen Soundeffekte von Jelly Harbor, nur auf dem eigenen Bildschirm.
--
-- 1. Rezepte (Tabelle REZEPTE unten): Für jeden Klang-Namen steht dort, welche Datei, wie laut,
--    wie hoch (Tonhöhe) und wie oft er höchstens kommen darf. Hier kannst du alles einstellen.
-- 2. Klaenge.spiele(name, wert): Andere Client-Module (Shop, Karte, Lobby ...) rufen das auf.
-- 3. Server-Klänge: Der Server schickt über ReplicatedStorage.Remotes.Klang Namen wie "JobStart"
--    oder "Pflueck" (Liste SERVER_KLAENGE). Gibt es das Remote nicht, bleibt es einfach still.
-- 4. Von selbst: Perlen steigen -> Perlen-Glöckchen, Booster oder Turbo -> Wusch,
--    ProximityPrompt ausgelöst -> leiser Klick, Fahrt-Bildschirm nach einem Teleport weg -> Ankunft.
-- 5. Figuren-Klänge: Roblox legt an jede Figur eigene Standard-Klänge (Springen, Landen, Laufen ...).
--    Die werden hier weich und wabbelig umgestimmt (Tabelle FIGUR_KLAENGE).
--
-- Es gibt nur eingebaute Roblox-Klänge (rbxasset://sounds/...), keine Asset-IDs.
-- Alle Klänge laufen über zwei SoundGroups in SoundService:
--   "JellyOberflaeche" (Knöpfe, Fenster, Perlen) und "JellyEffekte" (Figuren, Jobs, Plopp, Wasser).
-- Alles ist mit pcall geschützt: Ein Fehler hier macht höchstens einen Klang stumm, nie das Spiel kaputt.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Klaenge = {}

---------------------------------------------------------------- Einstellungen

-- Gesamtlautstärke der beiden Gruppen (0 = stumm, 1 = voll). Damit alles leiser oder lauter wird.
local GRUPPEN = {
	JellyOberflaeche = 0.6, -- Knöpfe, Fenster, Perlen, Fähren
	JellyEffekte = 0.7, -- Figuren, Jobs, Plopp, Wasser
}

-- So heißen die Dateien: "rbxasset://sounds/" .. datei. Ausnahme: eine Datei, die schon mit
-- "rbxassetid://" beginnt, ist ein hochgeladener Klang (Config.Klaenge) und bleibt, wie sie ist.
local PFAD = "rbxasset://sounds/"
-- Hochgeladene Klänge, von denen nur die ersten Sekunden spielen sollen: { [datei] = Sekunden }
local NUR_ANFANG: { [string]: number } = {}
local function pfadVon(datei: string): string
	if string.sub(datei, 1, 13) == "rbxassetid://" then
		return datei
	end
	return PFAD .. datei
end

-- Aufbau eines Rezepts:
--   datei    = Dateiname (nur eingebaute Roblox-Klänge, genau so geschrieben)
--   laut     = Lautstärke (die meisten liegen zwischen 0,2 und 0,4)
--   tempo    = { von, bis }: Abspielgeschwindigkeit = Tonhöhe (1 = normal, 2 = eine Oktave höher).
--              Jedes Mal wird zufällig ein Wert dazwischen genommen, damit es lebendig klingt.
--   abstand  = so viele Sekunden müssen mindestens zwischen zwei gleichen Klängen liegen
--   ort      = "Oberflaeche" (überall gleich laut, für Knöpfe und Fenster) oder
--              "Figur" (kommt vom eigenen Glibb, leise im Raum)
--   folge    = mehrere Töne nacheinander, je { nach = Sekunden ab Start, tempo = Faktor,
--              laut = Faktor (optional), datei = andere Datei (optional) }
--   proWert  = (optional) Tonhöhe ändert sich so stark pro "wert" (z. B. Beeren im Bauch)
--   wertMax  = (optional) größter "wert", der noch etwas ändert
--   stufen   = (optional) bei wert ab stufen[1] ein Ton mehr aus der folge, ab stufen[2] noch einer ...
--   dauer    = (optional) so viele Sekunden lang ist die Datei ungefähr (zum Aufräumen, Standard 3)
local REZEPTE: { [string]: { [string]: any } } = {
	------------------------------------------------ Knöpfe und Fenster
	-- ProximityPrompt ausgelöst (E gedrückt): kurzer, weicher Klick
	Klick = { datei = "button.wav", laut = 0.22, tempo = { 1.15, 1.25 }, abstand = 0.12, ort = "Oberflaeche" },
	-- Shop-Fenster auf und zu: weiches Wusch
	FensterAuf = { datei = "swoosh.wav", laut = 0.2, tempo = { 1.25, 1.32 }, abstand = 0.2, ort = "Oberflaeche" },
	FensterZu = { datei = "swoosh.wav", laut = 0.15, tempo = { 1.02, 1.08 }, abstand = 0.2, ort = "Oberflaeche" },
	-- Große Karte auf und zu: hohes, kurzes Rascheln wie Papier
	KarteAuf = { datei = "swoosh.wav", laut = 0.18, tempo = { 1.55, 1.65 }, abstand = 0.2, ort = "Oberflaeche" },
	KarteZu = { datei = "swoosh.wav", laut = 0.14, tempo = { 1.38, 1.45 }, abstand = 0.2, ort = "Oberflaeche" },
	-- Kauf geklappt (Server-Signal "Gekauft" aus Shop.luau): fröhliche, aufsteigende Töne (Dur-Dreiklang und Oktave)
	Gekauft = {
		datei = "electronicpingshort.wav",
		laut = 0.24,
		tempo = { 1, 1 },
		abstand = 0.8,
		ort = "Oberflaeche",
		folge = {
			{ nach = 0, tempo = 1 },
			{ nach = 0.09, tempo = 1.26 },
			{ nach = 0.18, tempo = 1.5 },
			{ nach = 0.3, tempo = 2, laut = 0.8 },
		},
	},

	------------------------------------------------ Perlen und Tempo
	-- Perlen dazubekommen: helles Glöckchen. Bei mehr Perlen (stufen) zwei oder drei Töne.
	Perlen = {
		datei = "electronicpingshort.wav",
		laut = 0.22,
		tempo = { 1.48, 1.52 },
		abstand = 0.15,
		ort = "Oberflaeche",
		stufen = { 10, 50 },
		folge = {
			{ nach = 0, tempo = 1 },
			{ nach = 0.08, tempo = 1.335 },
			{ nach = 0.16, tempo = 1.5, laut = 0.85 },
		},
	},
	-- Speed-Booster oder Turbo-Glibb bekommen
	Wusch = { datei = "rocket whoosh 01.wav", laut = 0.26, tempo = { 1.1, 1.18 }, abstand = 1, ort = "Oberflaeche" },
}

-- Fähren (Lobby "Wackelkai")
REZEPTE.Einsteigen = {
	datei = "electronicpingshort.wav",
	laut = 0.2,
	tempo = { 1, 1 },
	abstand = 0.5,
	ort = "Oberflaeche",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.1, tempo = 1.5 } },
}
REZEPTE.Aussteigen = {
	datei = "electronicpingshort.wav",
	laut = 0.16,
	tempo = { 1.5, 1.5 },
	abstand = 0.5,
	ort = "Oberflaeche",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.1, tempo = 0.667 } },
}
-- Countdown 3-2-1: leises Ticken, das letzte ist am höchsten (wert = Sekunden bis zum Ablegen)
REZEPTE.Countdown = {
	datei = "electronicpingshort.wav",
	laut = 0.16,
	tempo = { 1.26, 1.26 },
	abstand = 0.5,
	ort = "Oberflaeche",
	proWert = -0.1,
	wertMax = 3,
}
-- Ablegen: zweimal die Schiffsglocke, danach ein tiefes Horn in zwei Tönen
REZEPTE.Abfahrt = {
	datei = "electronicpingshort.wav",
	laut = 0.2,
	tempo = { 0.75, 0.75 },
	abstand = 3,
	ort = "Oberflaeche",
	folge = {
		{ nach = 0, tempo = 1 },
		{ nach = 0.28, tempo = 1, laut = 0.8 },
		{ nach = 0.7, tempo = 0.75, laut = 1.5, datei = "bass.wav" },
		{ nach = 1.15, tempo = 0.63, laut = 1.5, datei = "bass.wav" },
	},
	dauer = 4,
}
-- Angekommen: sanfter Willkommens-Dreiklang
REZEPTE.Ankunft = {
	datei = "electronicpingshort.wav",
	laut = 0.18,
	tempo = { 1, 1 },
	abstand = 3,
	ort = "Oberflaeche",
	folge = {
		{ nach = 0, tempo = 1 },
		{ nach = 0.12, tempo = 1.26 },
		{ nach = 0.24, tempo = 1.5 },
		{ nach = 0.4, tempo = 2, laut = 0.7 },
	},
}

------------------------------------------------ Klänge, die der Server schickt (eigene Jobs)
-- Job, Schicht oder Ernte angefangen: zwei Töne nach oben
REZEPTE.JobStart = {
	datei = "electronicpingshort.wav",
	laut = 0.2,
	tempo = { 1.12, 1.12 },
	abstand = 0.5,
	ort = "Oberflaeche",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.1, tempo = 1.335 } },
}
-- Paket verschluckt: ein satter Gelee-Schluck
REZEPTE.Schlupp = { datei = "kerplunk.wav", laut = 0.34, tempo = { 1, 1.1 }, abstand = 0.3, ort = "Figur" }
-- Beere gepflückt: helles "Plip", wird mit jeder Beere im Bauch etwas höher (wert = 1 bis 8)
REZEPTE.Pflueck = {
	datei = "kerplunk.wav",
	laut = 0.26,
	tempo = { 1.65, 1.72 },
	abstand = 0.08,
	ort = "Figur",
	proWert = 0.045,
	wertMax = 8,
}
-- Kiste vom Band genommen oder aufgehoben: kurzes, leichtes "Tock"
REZEPTE.KisteAuf = { datei = "impact_bodyfall.mp3", laut = 0.22, tempo = { 1.45, 1.55 }, abstand = 0.2, ort = "Figur" }
-- Kiste abgestellt: dumpfes "Tock" und ein Ping, der mit jeder Kiste der Schicht etwas höher wird
REZEPTE.KisteAb = {
	datei = "impact_bodyfall.mp3",
	laut = 0.28,
	tempo = { 1.12, 1.18 },
	abstand = 0.2,
	ort = "Figur",
	proWert = 0.03,
	wertMax = 10,
	folge = {
		{ nach = 0, tempo = 1 },
		{ nach = 0.08, tempo = 1.1, laut = 0.6, datei = "electronicpingshort.wav" },
	},
}
-- Beim Umplumpsen fliegt das Getragene heraus: Gummi-Flitsch
REZEPTE.Plopp = {
	datei = "rubber band sling shot.mp3",
	laut = 0.24,
	tempo = { 1.15, 1.25 },
	abstand = 0.4,
	ort = "Figur",
}
-- Gleitschirm (Gleitschirm.luau, Client): Schirm geht auf (tiefes, langes Wusch) und Landung (weiches Plumpsen)
REZEPTE.SchirmAuf = { datei = "swoosh.wav", laut = 0.3, tempo = { 0.62, 0.68 }, abstand = 1, ort = "Figur" }
REZEPTE.SchirmLandung = { datei = "swoosh.wav", laut = 0.18, tempo = { 0.95, 1.02 }, abstand = 1, ort = "Figur" }
-- Lieferung bezahlt: Briefkasten-Klappe (das Perlen-Glöckchen kommt extra, wenn die Perlen steigen)
REZEPTE.Abgeliefert = { datei = "switch3.wav", laut = 0.24, tempo = { 1.05, 1.12 }, abstand = 0.4, ort = "Figur" }
-- Extra-Belohnung: kleine Siegesmelodie
REZEPTE.Bonus = {
	datei = "victory.wav",
	laut = 0.22,
	tempo = { 1.05, 1.05 },
	abstand = 1.5,
	ort = "Oberflaeche",
	dauer = 5,
}
-- Etwas geht nicht (falscher Briefkasten, nichts zum Abgeben, Kauf abgelehnt ...): zwei tiefe Töne nach unten
REZEPTE.Nein = {
	datei = "electronicpingshort.wav",
	laut = 0.2,
	tempo = { 0.75, 0.75 },
	abstand = 0.6,
	ort = "Oberflaeche",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.13, tempo = 0.84 } },
}

------------------------------------------------ Zeitungsrunde (ZeitungJob.luau, ZeitungUi.luau)
-- Alle schickt der Server; ZeitungLand spielt ZeitungUi auch selbst, wenn eine fremde Zeitung in der Nähe landet.
-- Zeitung geworfen (helles, kurzes Wusch)
REZEPTE.ZeitungWurf = { datei = "swoosh.wav", laut = 0.22, tempo = { 1.7, 1.85 }, abstand = 0.15, ort = "Figur" }
-- Zeitung landet am Boden oder bei einem Bewohner (weiches Papier-Flapp)
REZEPTE.ZeitungLand = { datei = "woodgrass.mp3", laut = 0.22, tempo = { 1.3, 1.45 }, abstand = 0.15, ort = "Figur" }
-- Zugestellt: Briefkasten-Klappe und ein Ping, der mit jedem Haus der Runde höher wird (wert = 1 bis 6)
REZEPTE.ZeitungRein = {
	datei = "switch3.wav",
	laut = 0.24,
	tempo = { 1.15, 1.2 },
	abstand = 0.2,
	ort = "Oberflaeche",
	proWert = 0.04,
	wertMax = 6,
	folge = {
		{ nach = 0, tempo = 1 },
		{ nach = 0.07, tempo = 1.1, laut = 0.6, datei = "electronicpingshort.wav" },
	},
}
-- Volltreffer: "Klong" auf dem Blech und drei schnelle Töne nach oben
REZEPTE.ZeitungVoll = {
	datei = "metal2.mp3",
	laut = 0.2,
	tempo = { 1.5, 1.6 },
	abstand = 0.3,
	ort = "Oberflaeche",
	folge = {
		{ nach = 0, tempo = 1 },
		{ nach = 0.06, tempo = 0.8, laut = 1.1, datei = "electronicpingshort.wav" },
		{ nach = 0.14, tempo = 1.0, laut = 1.1, datei = "electronicpingshort.wav" },
		{ nach = 0.22, tempo = 1.2, laut = 1.0, datei = "electronicpingshort.wav" },
	},
}
-- Zeitung aufgehoben: kurzes Papier-Rascheln (anderes Gras-Geräusch als ZeitungLand)
REZEPTE.ZeitungAuf = { datei = "woodgrass2.mp3", laut = 0.16, tempo = { 1.9, 2.05 }, abstand = 0.15, ort = "Figur" }

------------------------------------------------ Holzfäller (HolzJob.luau, Holzfaeller.luau)
-- StammAuf, StammPlumps, StammAb und AxtAuf schickt der Server; HolzHieb, HolzKnarz, HolzRumms und StapelWeg
-- spielt Holzfaeller.luau selbst, wenn ein Baum in der Nähe gehackt wird oder fällt (auch bei anderen
-- Spielern) oder Stämme vom Holzplatz abgeholt werden.
-- Axt-Hieb: trockenes "Tock" mit Holzknacken, wird mit jedem Hieb etwas höher (wert = 1 bis 6)
-- Eingebaut gibt es keinen echten Axt-Schlag: dumpfer Schlag, gleich danach ein tiefes Holzknacken
-- (snap, langsam) und Splittern. Mit Config.Klaenge.AxtHiebId (hochgeladener oder Creator-Store-Klang)
-- spielt stattdessen dieser.
REZEPTE.HolzHieb = {
	datei = "hit.wav",
	laut = 0.32,
	tempo = { 0.6, 0.66 },
	abstand = 0.15,
	ort = "Figur",
	proWert = 0.03,
	wertMax = 6,
	folge = {
		{ nach = 0, tempo = 1 },
		{ nach = 0.01, tempo = 0.85, laut = 0.9, datei = "snap.wav" },
		{ nach = 0.05, tempo = 1.6, laut = 0.5, datei = "woodgrass.mp3" },
	},
}
do
	local ok, Config = pcall(function()
		return require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")) :: any
	end)
	local id = if ok
			and type(Config) == "table"
			and type(Config.Klaenge) == "table"
		then tonumber(Config.Klaenge.AxtHiebId)
		else nil
	if id and id > 0 then
		local datei = "rbxassetid://" .. string.format("%d", id)
		local bis = tonumber(Config.Klaenge.AxtHiebBis)
		if bis and bis > 0 then
			NUR_ANFANG[datei] = bis
		end
		REZEPTE.HolzHieb = {
			datei = datei,
			laut = 0.5,
			tempo = { 0.95, 1.05 },
			abstand = 0.15,
			ort = "Figur",
		}
	end
end
-- Baum kippt: tiefes, gedehntes Knarzen und ein Rauschen
REZEPTE.HolzKnarz = {
	datei = "rubber band.mp3",
	laut = 0.26,
	tempo = { 0.45, 0.5 },
	abstand = 0.5,
	ort = "Figur",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.35, tempo = 1, laut = 0.6, datei = "swordlunge.wav" } },
	dauer = 4,
}
-- Baum schlägt auf: dumpfer Rumms
REZEPTE.HolzRumms = {
	datei = "impact_bodyfall.mp3",
	laut = 0.42,
	tempo = { 0.55, 0.6 },
	abstand = 0.3,
	ort = "Figur",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.05, tempo = 1, laut = 0.6, datei = "collide.wav" } },
}
-- Stamm auf die Schulter: Holz und ein Gummi-Schnalzen
REZEPTE.StammAuf = {
	datei = "woodgrass.mp3",
	laut = 0.26,
	tempo = { 1, 1.08 },
	abstand = 0.3,
	ort = "Figur",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.06, tempo = 1.6, laut = 0.6, datei = "rubber band.mp3" } },
}
-- Stamm von der Schulter gerollt
REZEPTE.StammPlumps = { datei = "impact_bodyfall.mp3", laut = 0.3, tempo = { 0.8, 0.9 }, abstand = 0.4, ort = "Figur" }
-- Stamm abgeladen: Holz auf Holz und ein Ping, der mit jedem Stamm des Auftrags höher wird
REZEPTE.StammAb = {
	datei = "woodgrass2.mp3",
	laut = 0.3,
	tempo = { 0.95, 1.02 },
	abstand = 0.2,
	ort = "Figur",
	proWert = 0.03,
	wertMax = 15,
	folge = { { nach = 0, tempo = 1 }, { nach = 0.1, tempo = 1.2, laut = 0.6, datei = "electronicpingshort.wav" } },
}
-- Runden mit Countdown (Holzfäller, Bergwerk; JobUhr.luau): in den letzten 10 Sekunden jede Sekunde ein
-- leises Ticken (wert = Restsekunden: zum Ende hin höher), am Ende vom Server "ZeitUm" (drei Töne abwärts)
REZEPTE.UhrTick = {
	datei = "electronicpingshort.wav",
	laut = 0.14,
	tempo = { 1.6, 1.6 },
	abstand = 0.5,
	ort = "Oberflaeche",
	proWert = -0.03,
	wertMax = 10,
}
REZEPTE.ZeitUm = {
	datei = "electronicpingshort.wav",
	laut = 0.24,
	tempo = { 1.2, 1.2 },
	abstand = 1,
	ort = "Oberflaeche",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.16, tempo = 0.84 }, { nach = 0.32, tempo = 0.67, laut = 1.2 } },
}
-- Axt zurückgehängt: kurzes Metall-Klirren
REZEPTE.AxtAuf = { datei = "metal2.mp3", laut = 0.2, tempo = { 1.35, 1.45 }, abstand = 0.4, ort = "Figur" }
-- Stämme vom Holzplatz abgeholt: weiches, tiefes Wusch und ein heller Ping (spielt Holzfaeller.luau)
REZEPTE.StapelWeg = {
	datei = "swoosh.wav",
	laut = 0.18,
	tempo = { 0.8, 0.86 },
	abstand = 0.3,
	ort = "Figur",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.15, tempo = 1.5, laut = 0.8, datei = "electronicpingshort.wav" } },
	dauer = 1,
}

------------------------------------------------ Bergwerk (BergbauJob.luau, Bergbau.luau)
-- ErzPlopp, ErzKling, ErzRein und HackeAuf schickt der Server; ErzSchlag und LoreRumpel spielt Bergbau.luau
-- selbst (auch bei anderen Spielern in der Nähe, mit denselben Grenzen wie die Holz-Hiebe).
-- Hacke trifft Erz: helles "Pink" auf Stein, wird mit jedem Schlag etwas höher (wert = 1 bis 4)
REZEPTE.ErzSchlag = {
	datei = "metalstone3.mp3",
	laut = 0.3,
	tempo = { 1.05, 1.15 },
	abstand = 0.15,
	ort = "Figur",
	proWert = 0.05,
	wertMax = 4,
	folge = { { nach = 0, tempo = 1 }, { nach = 0.02, tempo = 1.4, laut = 0.5, datei = "stone.mp3" } },
}
-- Erzbrocken springt in den Bauch: Steinchen und ein weiches Plopp
REZEPTE.ErzPlopp = {
	datei = "stone2.mp3",
	laut = 0.26,
	tempo = { 1.3, 1.4 },
	abstand = 0.2,
	ort = "Figur",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.05, tempo = 1.2, laut = 0.7, datei = "paintball.wav" } },
}
-- Gold (wert 1) oder Gelee-Kristall (wert 2): glitzerndes Klingen, zwei Töne nach oben
REZEPTE.ErzKling = {
	datei = "ice2.mp3",
	laut = 0.22,
	tempo = { 1.5, 1.5 },
	abstand = 0.3,
	ort = "Oberflaeche",
	proWert = 0.15,
	wertMax = 2,
	folge = { { nach = 0, tempo = 1 }, { nach = 0.12, tempo = 1.26, laut = 0.8, datei = "electronicpingshort.wav" } },
}
-- Brocken kullert in die Lore: Metall und Stein, höher je voller die Lore (wert = Füllung 1 bis 12)
REZEPTE.ErzRein = {
	datei = "metal.mp3",
	laut = 0.22,
	tempo = { 1.2, 1.28 },
	abstand = 0.1,
	ort = "Figur",
	proWert = 0.03,
	wertMax = 12,
	folge = { { nach = 0, tempo = 1 }, { nach = 0.04, tempo = 1.1, laut = 0.7, datei = "stone2.mp3" } },
}
-- Spitzhacke genommen oder zurückgehängt: kurzes Metall-Klirren (tiefer als AxtAuf)
REZEPTE.HackeAuf = { datei = "metal3.mp3", laut = 0.2, tempo = { 1.15, 1.25 }, abstand = 0.4, ort = "Figur" }
-- Lore rollt: Rattern über die Schwellen und ein tiefes Grollen
REZEPTE.LoreRumpel = {
	datei = "clickfast.mp3",
	laut = 0.24,
	tempo = { 0.55, 0.6 },
	abstand = 1,
	ort = "Figur",
	folge = { { nach = 0, tempo = 1 }, { nach = 0, tempo = 0.5, laut = 0.6, datei = "bass.mp3" } },
	dauer = 3,
}

------------------------------------------------ Navigation (große Karte und Navi.luau)
-- Ziel auf der großen Karte angeklickt: weicher, kurzer Klick
REZEPTE.NaviAuswahl = {
	datei = "button.wav",
	laut = 0.18,
	tempo = { 1.38, 1.46 },
	abstand = 0.1,
	ort = "Oberflaeche",
}
-- Navigation gestartet ("Hinführen"): zwei helle Töne nach oben, höher und weiter als beim JobStart
REZEPTE.NaviStart = {
	datei = "electronicpingshort.wav",
	laut = 0.18,
	tempo = { 1.34, 1.34 },
	abstand = 0.4,
	ort = "Oberflaeche",
	folge = {
		{ nach = 0, tempo = 0.75, laut = 0.7, datei = "switch3.wav" },
		{ nach = 0.03, tempo = 1 },
		{ nach = 0.14, tempo = 1.5 },
	},
}
-- Navigation beendet: dieselben zwei Töne nach unten
REZEPTE.NaviEnde = {
	datei = "electronicpingshort.wav",
	laut = 0.15,
	tempo = { 1.34, 1.34 },
	abstand = 0.4,
	ort = "Oberflaeche",
	folge = { { nach = 0, tempo = 1.5 }, { nach = 0.12, tempo = 1 } },
}
-- Am Ziel angekommen: kleines Glockenspiel aus drei Tönen (Dur-Dreiklang nach oben)
REZEPTE.NaviAngekommen = {
	datei = "electronicpingshort.wav",
	laut = 0.2,
	tempo = { 1.12, 1.12 },
	abstand = 1,
	ort = "Oberflaeche",
	folge = {
		{ nach = 0, tempo = 1 },
		{ nach = 0.13, tempo = 1.26 },
		{ nach = 0.26, tempo = 1.5, laut = 0.9 },
	},
}

------------------------------------------------ Tasten-Parcours im Baumhausdorf (Tastenpfad.luau)
-- Auf eine schwebende Taste getreten: kurzer, heller Tastatur-Klick mit einem leisen, tiefen "Tock" darunter.
-- wert = Nummer der Taste: Jede Taste klingt ein klein wenig höher als die davor.
REZEPTE.TasteKlick = {
	datei = "button.wav",
	laut = 0.3,
	tempo = { 1.75, 1.9 },
	abstand = 0.06,
	ort = "Oberflaeche",
	proWert = 0.035,
	wertMax = 12,
	folge = { { nach = 0, tempo = 1 }, { nach = 0.012, tempo = 0.55, laut = 0.5, datei = "switch3.wav" } },
	dauer = 1,
}
-- Auf die Leertaste (Ziel) getreten: breiter, tieferer Klick
REZEPTE.LeertasteKlick = {
	datei = "button.wav",
	laut = 0.34,
	tempo = { 1.2, 1.25 },
	abstand = 0.3,
	ort = "Oberflaeche",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.02, tempo = 0.6, laut = 0.7, datei = "switch3.wav" } },
	dauer = 1,
}

------------------------------------------------ Angeln am Fischmarkt (FischJob.luau)
-- Angel auswerfen: Schwung durch die Luft, dann plumpst der Schwimmer ins Wasser
REZEPTE.AngelWurf = {
	datei = "swoosh.wav",
	laut = 0.22,
	tempo = { 1.05, 1.12 },
	abstand = 0.4,
	ort = "Figur",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.35, tempo = 1.4, laut = 0.8, datei = "kerplunk.wav" } },
	dauer = 2,
}
-- Biss: der Schwimmer taucht zweimal schnell unter (gut hörbar, damit man rechtzeitig einholt)
REZEPTE.AngelBiss = {
	datei = "kerplunk.wav",
	laut = 0.34,
	tempo = { 1.5, 1.6 },
	abstand = 0.5,
	ort = "Oberflaeche",
	folge = {
		{ nach = 0, tempo = 1 },
		{ nach = 0.16, tempo = 1.25 },
		{ nach = 0.3, tempo = 1, laut = 0.7, datei = "electronicpingshort.wav" },
	},
	dauer = 2,
}
-- Fisch gefangen: Platsch aus dem Wasser und Schlupp in den Bauch (wird mit jedem Fisch etwas höher)
REZEPTE.FischRein = {
	datei = "splat.wav",
	laut = 0.3,
	tempo = { 1.2, 1.3 },
	abstand = 0.3,
	ort = "Figur",
	proWert = 0.05,
	wertMax = 5,
	folge = { { nach = 0, tempo = 1 }, { nach = 0.4, tempo = 1.5, laut = 0.6, datei = "rubber band.mp3" } },
	dauer = 2,
}

------------------------------------------------ Inselboot und Schatzsuche (Inselboot.luau, Schatzsuche.luau)
-- Bootsglocke am Anleger ("Boot rufen"): zweimal die Schiffsglocke
-- Autohupe (Server-Signal "Hupe" aus Fahrzeuge.luau an alle in der Nähe): zweimal tief "düt-düt"
REZEPTE.Hupe = {
	datei = "electronicpingshort.wav",
	laut = 0.3,
	tempo = { 0.5, 0.5 },
	abstand = 0.5,
	ort = "Oberflaeche",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.17, tempo = 1.06 } },
}
REZEPTE.Klingel = {
	datei = "electronicpingshort.wav",
	laut = 0.2,
	tempo = { 0.75, 0.75 },
	abstand = 1,
	ort = "Oberflaeche",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.28, tempo = 1, laut = 0.8 } },
	dauer = 2,
}
-- Inselboot legt ab: tiefes Horn in zwei Tönen
REZEPTE.Bootshorn = {
	datei = "bass.wav",
	laut = 0.3,
	tempo = { 0.75, 0.75 },
	abstand = 3,
	ort = "Oberflaeche",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.45, tempo = 0.84 } },
	dauer = 3,
}
-- Rennbahn (Rennen.luau spielt sie selbst): Start-Ampel. Bei jedem Gelb ein kurzer Piep, bei Grün ein hoher,
-- längerer Doppelton
REZEPTE.AmpelPiep = {
	datei = "electronicpingshort.wav",
	laut = 0.26,
	tempo = { 0.9, 0.9 },
	abstand = 0.25,
	ort = "Oberflaeche",
	dauer = 1,
}
REZEPTE.AmpelLos = {
	datei = "electronicpingshort.wav",
	laut = 0.32,
	tempo = { 1.35, 1.35 },
	abstand = 0.5,
	ort = "Oberflaeche",
	folge = { { nach = 0, tempo = 1 }, { nach = 0.09, tempo = 1, laut = 0.9 } },
	dauer = 1,
}
-- Metalldetektor: kurzes Piepen, je näher am Schatz, desto höher (wert 1 .. 10)
REZEPTE.DetektorPiep = {
	datei = "electronicpingshort.wav",
	laut = 0.16,
	tempo = { 1.6, 1.6 },
	abstand = 0.05,
	ort = "Oberflaeche",
	proWert = 0.07,
	wertMax = 10,
	dauer = 1,
}
-- Schatz gefunden: Grollen im Sand, während die Kiste hochkommt (die Fanfare spielen danach Bonus und Perlen)
REZEPTE.SchatzAuf = {
	datei = "stone2.mp3",
	laut = 0.32,
	tempo = { 0.55, 0.6 },
	abstand = 1,
	ort = "Oberflaeche",
	folge = {
		{ nach = 0, tempo = 1 },
		{ nach = 0.35, tempo = 0.9, laut = 0.9 },
		{ nach = 0.75, tempo = 1.1, laut = 0.8 },
	},
	dauer = 3,
}

-- Nur diese Namen darf der Server über das Remote "Klang" schicken (alle anderen werden ignoriert)
local SERVER_KLAENGE = {
	JobStart = true,
	Schlupp = true,
	Pflueck = true,
	KisteAuf = true,
	KisteAb = true,
	Plopp = true,
	Abgeliefert = true,
	Bonus = true,
	Nein = true,
	Gekauft = true, -- vom Shop (Shop.luau), Ablehnungen dort kommen als "Nein"
	-- Zeitungsrunde (ZeitungJob.luau)
	ZeitungWurf = true,
	ZeitungLand = true,
	ZeitungRein = true,
	ZeitungVoll = true,
	ZeitungAuf = true,
	-- Holzfäller (HolzJob.luau); HolzHieb, HolzKnarz und HolzRumms spielt Holzfaeller.luau selbst
	StammAuf = true,
	StammPlumps = true,
	StammAb = true,
	AxtAuf = true,
	-- Bergwerk (BergbauJob.luau); ErzSchlag und LoreRumpel spielt Bergbau.luau selbst
	ErzPlopp = true,
	ErzKling = true,
	ErzRein = true,
	HackeAuf = true,
	-- Ende einer Runde mit Countdown (Jobs.uhrStarten)
	ZeitUm = true,
	-- Angeln am Fischmarkt (FischJob.luau)
	AngelWurf = true,
	AngelBiss = true,
	FischRein = true,
	-- Inselboot und Schatzsuche (Inselboot.luau, Schatzsuche.luau)
	Klingel = true,
	SchatzAuf = true,
	-- Autos (Fahrzeuge.luau)
	Hupe = true,
}

-- Standard-Klänge der Figuren (Roblox-Skript "RbxCharacterSounds"), weich und wabbelig umgestimmt.
--   datei = neue Datei (fehlt sie, bleibt die alte)
--   laut  = Lautstärke (fehlt sie, bestimmt Roblox sie selbst, z. B. beim Landen je nach Fallhöhe)
--   tempo = Tonhöhe
--   zufall = bei jedem Sprung zufällig bis zu so viel höher oder tiefer (0,1 = 10 %)
local FIGUR_KLAENGE: { [string]: { [string]: any } } = {
	Jumping = { datei = "short spring sound.wav", laut = 0.3, tempo = 1.1, zufall = 0.1 }, -- Boing
	Landing = { datei = "splat.wav", tempo = 1.1 }, -- weiches Platsch (nur nach hohem Fall)
	GettingUp = { datei = "rubber band.mp3", laut = 0.26, tempo = 1.35 }, -- gummiges Aufrappeln
	Running = { laut = 0.3, tempo = 1.3 }, -- Schritte bleiben, nur tiefer und weicher (Roblox: 1,85)
	Climbing = { laut = 0.3, tempo = 1.2 },
	Died = { datei = "kerplunk.wav", laut = 0.3, tempo = 0.75 }, -- sanftes "Plonk" statt "Uuuh"
	FreeFalling = { tempo = 0.85 }, -- Fallwind etwas tiefer
	Swimming = { laut = 0.35, tempo = 1.4 },
	Splash = { datei = "kerplunk.wav", tempo = 0.8 }, -- Gelee-"Plonk" ins Wasser (Effekte.luau spritzt dazu)
}

local MAX_AUF_EINMAL = 8 -- höchstens so viele neue Klänge in ZEITFENSTER Sekunden (gegen Lärm)
local ZEITFENSTER = 0.4
local RUHE_NACH_START = 8 -- so lange nach dem Start kein Wusch (Booster/Turbo werden dann erst geladen)
local FIGUR_ROLLOFF = { min = 14, max = 90 } -- Studs: bis min voll laut, ab max nicht mehr zu hören

---------------------------------------------------------------- Hilfsfunktionen

local spieler = Players.LocalPlayer
local gestartet = false
local startZeit = os.clock()
local zuletzt: { [string]: number } = {} -- Name -> wann zuletzt gespielt (os.clock)
local letzteStarts: { number } = {} -- Startzeiten der letzten Klänge (für MAX_AUF_EINMAL)
local gewarnt: { [string]: boolean } = {}
local ordner: Folder? = nil -- Ordner in SoundService für die Oberflächen-Klänge
local gruppen: { [string]: SoundGroup } = {}

-- Warnung nur einmal je Stelle (sonst würde ein Fehler die Ausgabe fluten)
local function warnEinmal(wo: string, fehler: any)
	if gewarnt[wo] then
		return
	end
	gewarnt[wo] = true
	warn("[Jelly Harbor] Klaenge " .. wo .. ": " .. tostring(fehler))
end

local function setzeSicher(objekt: Instance, eigenschaft: string, wert: any)
	pcall(function()
		(objekt :: any)[eigenschaft] = wert
	end)
end

-- Gültige Zahl (keine Zahl, NaN oder unendlich -> nil)
local function zahlOderNil(wert: any): number?
	if typeof(wert) ~= "number" or wert ~= wert or wert == math.huge or wert == -math.huge then
		return nil
	end
	return wert
end

-- SoundGroup holen oder anlegen (gibt es schon eine mit dem Namen in SoundService, wird sie benutzt)
local function gruppe(name: string): SoundGroup?
	local g = gruppen[name]
	if g and g.Parent == SoundService then
		return g
	end
	local ok, ergebnis = pcall(function()
		local vorhanden = SoundService:FindFirstChild(name)
		if vorhanden and vorhanden:IsA("SoundGroup") then
			return vorhanden
		end
		local neu = Instance.new("SoundGroup")
		neu.Name = name
		neu.Volume = GRUPPEN[name] or 0.6
		neu.Parent = SoundService
		return neu
	end)
	if ok and ergebnis then
		gruppen[name] = ergebnis
		return ergebnis
	end
	warnEinmal("SoundGroup " .. name, ergebnis)
	return nil
end

-- Ordner für die Oberflächen-Klänge (Klänge in SoundService sind überall gleich laut, also 2D)
local function klangOrdner(): Folder
	local f = ordner
	if f and f.Parent == SoundService then
		return f
	end
	local neu = Instance.new("Folder")
	neu.Name = "JellyKlaenge"
	neu.Parent = SoundService
	ordner = neu
	return neu
end

-- HumanoidRootPart der eigenen Figur (nil, wenn es gerade keine gibt)
local function eigeneWurzel(): BasePart?
	local figur = spieler and spieler.Character
	local wurzel = figur and figur:FindFirstChild("HumanoidRootPart")
	if wurzel and wurzel:IsA("BasePart") then
		return wurzel
	end
	return nil
end

-- Darf gerade noch ein Klang dazukommen? (höchstens MAX_AUF_EINMAL in ZEITFENSTER Sekunden)
local function platzFrei(): boolean
	local jetzt = os.clock()
	local i = 1
	while i <= #letzteStarts do
		if jetzt - letzteStarts[i] > ZEITFENSTER then
			table.remove(letzteStarts, i)
		else
			i += 1
		end
	end
	if #letzteStarts >= MAX_AUF_EINMAL then
		return false
	end
	table.insert(letzteStarts, jetzt)
	return true
end

-- Einen einzelnen Ton abspielen. Der Sound räumt sich danach selbst weg (Debris und Ended).
local function ton(name: string, datei: string, laut: number, tempo: number, ort: string, dauer: number)
	if not platzFrei() then
		return
	end
	local s = Instance.new("Sound")
	s.Name = "Klang_" .. name
	s.SoundId = pfadVon(datei)
	local bis = NUR_ANFANG[datei]
	if bis then
		-- von einem längeren hochgeladenen Klang nur den Anfang (z. B. den ersten von mehreren Schlägen)
		setzeSicher(s, "PlaybackRegionsEnabled", true)
		setzeSicher(s, "PlaybackRegion", NumberRange.new(0, bis))
	end
	s.Volume = math.clamp(laut, 0, 1)
	s.PlaybackSpeed = math.clamp(tempo, 0.2, 3)
	s.Looped = false
	local wurzel = if ort == "Figur" then eigeneWurzel() else nil
	setzeSicher(s, "SoundGroup", gruppe(if ort == "Figur" then "JellyEffekte" else "JellyOberflaeche"))
	if wurzel then
		-- vom eigenen Glibb aus, mit kleiner Reichweite
		setzeSicher(s, "RollOffMode", Enum.RollOffMode.InverseTapered)
		setzeSicher(s, "RollOffMinDistance", FIGUR_ROLLOFF.min)
		setzeSicher(s, "RollOffMaxDistance", FIGUR_ROLLOFF.max)
		s.Parent = wurzel
	else
		s.Parent = klangOrdner()
	end
	s.Ended:Once(function()
		task.defer(function()
			pcall(s.Destroy, s)
		end)
	end)
	Debris:AddItem(s, math.clamp(dauer / s.PlaybackSpeed + 0.5, 1, 12))
	s:Play()
end

-- Ein Rezept abspielen (mit Abstand-Sperre, Zufalls-Tonhöhe, Folge und wert)
local function spieleRezept(name: string, wert: number?)
	local r = REZEPTE[name]
	if not r then
		return -- unbekannter Name: nichts tun
	end
	local jetzt = os.clock()
	local abstand = zahlOderNil(r.abstand) or 0.1
	if zuletzt[name] and jetzt - zuletzt[name] < abstand then
		return
	end
	zuletzt[name] = jetzt

	local datei = if typeof(r.datei) == "string" then r.datei else "button.wav"
	local laut = zahlOderNil(r.laut) or 0.2
	local von, bis = 1, 1
	if typeof(r.tempo) == "table" then
		von = zahlOderNil(r.tempo[1]) or 1
		bis = zahlOderNil(r.tempo[2]) or von
	end
	local tempo = von + (bis - von) * math.random()

	-- wert verändert die Tonhöhe (z. B. mehr Beeren = höher)
	local proWert = zahlOderNil(r.proWert)
	if wert and proWert then
		local w = math.clamp(wert, 1, zahlOderNil(r.wertMax) or 10)
		tempo *= 1 + proWert * (math.floor(w) - 1)
	end

	-- stufen: wie viele Töne der Folge (bei mehr wert mehr Töne)
	local folge = if typeof(r.folge) == "table" and #r.folge > 0 then r.folge else { { nach = 0, tempo = 1 } }
	local anzahl = #folge
	if typeof(r.stufen) == "table" then
		anzahl = 1
		for _, grenze in r.stufen do
			if wert and typeof(grenze) == "number" and wert >= grenze then
				anzahl += 1
			end
		end
		anzahl = math.min(anzahl, #folge)
	end

	local ort = if r.ort == "Figur" then "Figur" else "Oberflaeche"
	local dauer = zahlOderNil(r.dauer) or 3
	for i = 1, anzahl do
		local note = folge[i]
		local nach = zahlOderNil(note.nach) or 0
		local noteDatei = if typeof(note.datei) == "string" then note.datei else datei
		local noteLaut = laut * (zahlOderNil(note.laut) or 1)
		local noteTempo = tempo * (zahlOderNil(note.tempo) or 1)
		local function los()
			local ok, fehler = pcall(ton, name, noteDatei, noteLaut, noteTempo, ort, dauer)
			if not ok then
				warnEinmal("Ton " .. name, fehler)
			end
		end
		if nach <= 0 then
			los()
		else
			task.delay(nach, los)
		end
	end
end

-- Öffentlich: einen Klang abspielen. Andere Module rufen das so auf: Klaenge.spiele("KarteAuf")
-- wert ist freiwillig (z. B. Anzahl Beeren). Unbekannte Namen und falsche Werte werden ignoriert.
function Klaenge.spiele(name: string, wert: number?)
	if typeof(name) ~= "string" then
		return
	end
	local ok, fehler = pcall(spieleRezept, name, zahlOderNil(wert))
	if not ok then
		warnEinmal("spiele " .. name, fehler)
	end
end

-- Öffentlich: die SoundGroup "JellyEffekte" oder "JellyOberflaeche" (z. B. für Effekte.luau), sonst nil
function Klaenge.gruppe(name: string): SoundGroup?
	if typeof(name) ~= "string" or GRUPPEN[name] == nil then
		return nil
	end
	local ok, g = pcall(gruppe, name)
	return if ok then g else nil
end

---------------------------------------------------------------- Perlen, Booster, Turbo

local letztePerlen: number? = nil -- nil = noch kein Wert gesehen (der erste Wert macht keinen Klang)
local letzterBooster: number? = nil
local letzterTurbo = false

-- Perlen gestiegen: Glöckchen (je mehr Perlen, desto mehr Töne). Weniger Perlen: kein Klang.
local function perlenGeaendert()
	local wert = zahlOderNil(spieler:GetAttribute("Perlen"))
	if not wert then
		return
	end
	local alt = letztePerlen
	letztePerlen = wert
	if alt ~= nil and wert > alt then
		Klaenge.spiele("Perlen", wert - alt)
	end
end

-- Booster verlängert (BoosterBis springt um mehr als 5 Sekunden nach vorne): Wusch
local function boosterGeaendert()
	local bis = zahlOderNil(spieler:GetAttribute("BoosterBis"))
	local alt = letzterBooster
	letzterBooster = bis
	if not bis or os.clock() - startZeit < RUHE_NACH_START then
		return
	end
	local ok, jetzt = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	local vorher = math.max(alt or 0, if ok and typeof(jetzt) == "number" then jetzt else 0)
	if bis > vorher + 5 then
		Klaenge.spiele("Wusch")
	end
end

-- Turbo-Glibb wird true: Wusch (nicht beim Laden direkt nach dem Start)
local function turboGeaendert()
	local an = spieler:GetAttribute("TurboPass") == true
	local vorher = letzterTurbo
	letzterTurbo = an
	if an and not vorher and os.clock() - startZeit >= RUHE_NACH_START then
		Klaenge.spiele("Wusch")
	end
end

---------------------------------------------------------------- Server-Klänge (Remote "Klang")

local klangVerbunden = false

local function verbindeKlang(remote: Instance)
	if klangVerbunden or not remote:IsA("RemoteEvent") then
		return
	end
	klangVerbunden = true
	remote.OnClientEvent:Connect(function(name: any, wert: any)
		-- Nur bekannte Namen; ein falscher "wert" wird einfach weggelassen
		if typeof(name) == "string" and SERVER_KLAENGE[name] then
			Klaenge.spiele(name, zahlOderNil(wert))
		end
	end)
end

-- Remote suchen, ohne den Start aufzuhalten: erst 10 s warten, danach auf ein spätes Anlegen hören
local function sucheKlangRemote()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
	if not remotes then
		-- Remotes kommen noch später: dann eben, sobald sie da sind
		local verbindung: RBXScriptConnection? = nil
		verbindung = ReplicatedStorage.ChildAdded:Connect(function(kind)
			if kind.Name == "Remotes" and verbindung then
				verbindung:Disconnect()
				task.spawn(sucheKlangRemote)
			end
		end)
		return
	end
	local remote = remotes:WaitForChild("Klang", 10)
	if remote then
		verbindeKlang(remote)
		return
	end
	-- (In der Lobby gibt es keine Jobs und darum vielleicht nie ein Klang-Remote.)
	local verbindung: RBXScriptConnection? = nil
	verbindung = remotes.ChildAdded:Connect(function(kind)
		if kind.Name == "Klang" and kind:IsA("RemoteEvent") then
			verbindeKlang(kind)
			if verbindung then
				verbindung:Disconnect()
			end
		end
	end)
	local spaet = remotes:FindFirstChild("Klang")
	if spaet then
		verbindeKlang(spaet)
	end
end

---------------------------------------------------------------- Ankunft nach einem Teleport

-- Ankunft.client.luau zeigt nach einer echten Fahrt den Fahrt-Bildschirm "JellyAnkunft".
-- Verschwindet er, sind wir angekommen: Willkommens-Klang. Höchstens 60 Sekunden warten.
local function warteAufAnkunft()
	local playerGui = spieler:FindFirstChildOfClass("PlayerGui") or spieler:WaitForChild("PlayerGui", 5)
	local bildschirm = playerGui and playerGui:FindFirstChild("JellyAnkunft")
	if not bildschirm then
		return
	end
	local ende = os.clock() + 60
	while bildschirm.Parent ~= nil and os.clock() < ende do
		task.wait(0.25)
	end
	if bildschirm.Parent == nil then
		Klaenge.spiele("Ankunft")
	end
end

---------------------------------------------------------------- Figuren-Klänge (alle Glibbs)

local gestimmt: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local beobachtet: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- Einen Standard-Klang der Figur einmal umstimmen (nur die Klänge direkt im HumanoidRootPart).
-- Roblox ändert später selbst noch Playing und manchmal Volume, das ist so gewollt.
local function stimmeKlang(sound: Instance)
	if gestimmt[sound] then
		return
	end
	if not sound:IsA("Sound") then
		-- Kein Sound, aber ein Figuren-Klang (z. B. AudioPlayer, wenn Roblox die neue Audio-API für die
		-- Figuren-Klänge benutzt)? Dann klappt das Umstimmen nicht: einmal Bescheid sagen statt still.
		local eltern = sound.Parent
		if
			eltern
			and eltern.Name == "HumanoidRootPart"
			and (FIGUR_KLAENGE[sound.Name] or sound.ClassName == "AudioPlayer")
		then
			warnEinmal(
				"Figur-API",
				sound.Name
					.. " ist ein "
					.. sound.ClassName
					.. " und kein Sound, die Figuren-Klänge bleiben unverändert."
					.. " Abhilfe: SoundService.CharacterSoundsUseNewApi auf Disabled stellen."
			)
		end
		return
	end
	local r = FIGUR_KLAENGE[sound.Name]
	local eltern = sound.Parent
	if not r or not eltern or eltern.Name ~= "HumanoidRootPart" then
		return
	end
	gestimmt[sound] = true
	if typeof(r.datei) == "string" then
		setzeSicher(sound, "SoundId", pfadVon(r.datei))
	end
	if zahlOderNil(r.laut) then
		setzeSicher(sound, "Volume", r.laut)
	end
	if zahlOderNil(r.tempo) then
		setzeSicher(sound, "PlaybackSpeed", r.tempo)
	end
	setzeSicher(sound, "SoundGroup", gruppe("JellyEffekte"))
end

-- Vor jedem Sprung: Boing ein kleines bisschen höher oder tiefer
local function sprungTon(figur: Model)
	local wurzel = figur:FindFirstChild("HumanoidRootPart")
	local s = wurzel and wurzel:FindFirstChild("Jumping")
	local r = FIGUR_KLAENGE.Jumping
	local basis = r and zahlOderNil(r.tempo)
	if s and s:IsA("Sound") and basis and gestimmt[s] then
		local zufall = zahlOderNil(r.zufall) or 0
		s.PlaybackSpeed = basis * (1 + (math.random() * 2 - 1) * zufall)
	end
end

local function beobachteFigur(figur: Model)
	if beobachtet[figur] then
		return
	end
	beobachtet[figur] = true
	-- Klänge, die schon da sind ...
	local wurzel = figur:FindFirstChild("HumanoidRootPart")
	if wurzel then
		for _, kind in wurzel:GetChildren() do
			pcall(stimmeKlang, kind)
		end
	end
	-- ... und solche, die erst später kommen (auch, wenn die Wurzel neu gestreamt wird)
	figur.DescendantAdded:Connect(function(neu)
		-- auch Nicht-Sounds direkt in der Wurzel (für die Warnung in stimmeKlang)
		if neu:IsA("Sound") or (neu.Parent and neu.Parent.Name == "HumanoidRootPart") then
			pcall(stimmeKlang, neu)
		end
	end)
	-- Sprung-Tonhöhe: Roblox spielt den Klang beim Zustand Jumping, wir ändern nur die Tonhöhe
	task.spawn(function()
		local humanoid = figur:FindFirstChildOfClass("Humanoid") or figur:WaitForChild("Humanoid", 20)
		if humanoid and humanoid:IsA("Humanoid") then
			humanoid.StateChanged:Connect(function(_alt, neu)
				if neu == Enum.HumanoidStateType.Jumping then
					pcall(sprungTon, figur)
				end
			end)
		end
	end)
end

local function beobachteSpieler(p: Player)
	local figur = p.Character
	if figur then
		local ok, fehler = pcall(beobachteFigur, figur)
		if not ok then
			warnEinmal("Figur", fehler)
		end
	end
	p.CharacterAdded:Connect(function(neu)
		local ok, fehler = pcall(beobachteFigur, neu)
		if not ok then
			warnEinmal("Figur", fehler)
		end
	end)
end

---------------------------------------------------------------- Start

-- Einen Teil starten: klappt er nicht, laufen die anderen trotzdem
local function geschuetzt(wo: string, fn: (...any) -> ...any, ...: any)
	local ok, fehler = pcall(fn, ...)
	if not ok then
		warnEinmal(wo, fehler)
	end
end

function Klaenge.start()
	if gestartet then
		return
	end
	gestartet = true
	startZeit = os.clock()
	gruppe("JellyOberflaeche")
	gruppe("JellyEffekte")

	-- Spieler-Attribute: der Wert, der schon da ist, macht keinen Klang
	geschuetzt("Attribute", function()
		letztePerlen = zahlOderNil(spieler:GetAttribute("Perlen"))
		letzterBooster = zahlOderNil(spieler:GetAttribute("BoosterBis"))
		letzterTurbo = spieler:GetAttribute("TurboPass") == true
		spieler:GetAttributeChangedSignal("Perlen"):Connect(function()
			geschuetzt("Perlen", perlenGeaendert)
		end)
		spieler:GetAttributeChangedSignal("BoosterBis"):Connect(function()
			geschuetzt("Booster", boosterGeaendert)
		end)
		spieler:GetAttributeChangedSignal("TurboPass"):Connect(function()
			geschuetzt("Turbo", turboGeaendert)
		end)
	end)

	-- Jeder ProximityPrompt, den wir selbst auslösen (E): leiser Klick
	geschuetzt("Prompts", function()
		ProximityPromptService.PromptTriggered:Connect(function(_prompt, wer)
			if wer == spieler then
				Klaenge.spiele("Klick")
			end
		end)
	end)

	-- Figuren-Klänge aller Spieler (auch von Spielern, die später kommen)
	geschuetzt("Spieler", function()
		for _, p in Players:GetPlayers() do
			beobachteSpieler(p)
		end
		Players.PlayerAdded:Connect(function(p)
			geschuetzt("Spieler", beobachteSpieler, p)
		end)
	end)

	-- Warten in eigenen Threads, damit der Start nicht aufgehalten wird
	task.spawn(geschuetzt, "Remote Klang", sucheKlangRemote)
	task.spawn(geschuetzt, "Ankunft", warteAufAnkunft)
end

return Klaenge
