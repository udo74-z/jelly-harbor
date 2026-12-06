-- Zentrale Einstellungen für Jelly Harbor.
-- Hier kann man Farben, Löhne und Physik-Werte ändern, ohne den restlichen Code anzufassen.

local Config = {}

Config.Farben = {
	Glibb = Color3.fromRGB(64, 140, 255), -- Standardfarbe der Glibbs (blau)
	Auge = Color3.fromRGB(255, 255, 255),
	Pupille = Color3.fromRGB(20, 24, 40),
	Blase = Color3.fromRGB(220, 240, 255),
	Paket = Color3.fromRGB(196, 150, 96),
}

-- Pastellfarben für die Häuser
Config.HausFarben = { -- Stil "Bonbon-Hafen": kräftigere Pastelltöne
	Color3.fromRGB(255, 179, 193), -- Erdbeercreme
	Color3.fromRGB(255, 224, 138), -- Vanille
	Color3.fromRGB(166, 236, 210), -- Minze
	Color3.fromRGB(181, 211, 255), -- Himmelblau
	Color3.fromRGB(217, 194, 255), -- Lavendel
	Color3.fromRGB(255, 201, 163), -- Aprikose
	Color3.fromRGB(200, 240, 160), -- Pistazie
	Color3.fromRGB(255, 209, 232), -- Zuckerwatte
}

Config.DachFarben = {
	Color3.fromRGB(255, 111, 142), -- Himbeere
	Color3.fromRGB(90, 142, 234), -- Blaubeere
	Color3.fromRGB(63, 191, 149), -- Minze
	Color3.fromRGB(155, 107, 255), -- Traube
	Color3.fromRGB(242, 169, 59), -- Karamell
	Color3.fromRGB(255, 138, 74), -- Orange
}

-- Geld
Config.StartPerlen = 0

-- Job: Bauch-Kurier
Config.Kurier = {
	Lohn = 40, -- Perlen pro Lieferung
	Bonus = 20, -- Extra-Perlen bei schneller Lieferung
	BonusZeit = 90, -- Sekunden für den Tempo-Bonus (dazu kommt SekundenProStud * Entfernung)
	ProStud = 0.1, -- Extra-Perlen pro Stud Luftlinie vom Postschalter zum Ziel (gerundet)
	SekundenProStud = 0.09, -- Extra-Bonuszeit pro Stud Luftlinie
}

-- Job: Kisten-Schicht in den Wabbel-Werken
-- Am Förderband eine Gelee-Kiste holen und zur Laderampe der großen Halle tragen. Eine Schicht hat
-- "Schicht" Kisten, danach gibt es den Schicht-Bonus. Ein Weg dauert etwa 6 bis 8 Sekunden.
Config.Kisten = {
	LohnProKiste = 15, -- Perlen pro abgeladener Kiste
	Schicht = 5, -- so viele Kisten hat eine Schicht
	SchichtBonus = 25, -- Extra-Perlen, wenn die ganze Schicht geschafft ist
	MaxAbstand = 12, -- Studs: so nah muss man beim Nehmen und Abladen an der Stelle stehen
	Liegezeit = 45, -- Sekunden: so lange bleibt eine heruntergefallene Kiste liegen
	MinZeit = 1, -- Sekunden: so lange dauert ein Weg mindestens (Schutz vor Teleport-Tricks)
}

-- Job: Gelee-Lieferjob mit dem Gelee-Express (Wabbel-Werke, LieferJob.luau)
-- Jede Kisten-Schicht schaltet genau eine Liefertour frei. Mit dem Lieferwagen 5 Gelee-Kisten an 5 Adressen
-- bringen (hinten ausladen, zum Briefkasten tragen), dann den Wagen zurückfahren.
-- Lohn pro Kiste = LohnProKiste + ProStud * Luftlinie vom letzten Halt (weite Wege bringen mehr).
-- Geschätzt: eine Tour dauert 2 bis 3 Minuten und bringt etwa 200 bis 280 Perlen (etwa 1,5 Perlen/s).
Config.Liefer = {
	Kisten = 5, -- so viele Adressen hat eine Tour
	LohnProKiste = 12, -- Grundlohn pro abgegebener Kiste
	ProStud = 0.08, -- Extra-Perlen pro Stud Luftlinie vom letzten Halt
	RueckgabeBonus = 25, -- Extra-Perlen, wenn der Wagen zurück an den Wabbel-Werken ist (plus ProStud)
	WagenAbstand = 40, -- Studs: so nah muss der Wagen beim Ausladen am Briefkasten stehen
	MaxAbstand = 12, -- Studs: so nah muss man beim Abgeben am Briefkasten stehen
	MinAdressAbstand = 80, -- Studs: so weit liegen zwei Adressen nacheinander mindestens auseinander
	MaxAdressAbstand = 450, -- und möglichst höchstens so weit
	Rueckgabe = 24, -- Studs: so nah am Stand oder an einem Abholplatz gilt der Wagen als zurück
}

-- Gruppen: Freunde auf dem Server einladen und Jobs zusammen machen (Server/Gruppe.luau, Client/GruppeUi.luau).
-- Wer in derselben Gruppe denselben Job macht, teilt sich den Lohn (Teamkasse): jede Auszahlung geht mit
-- TeamBonus obendrauf zu gleichen Teilen an alle, die gerade mitmachen. Pro Kopf verdient eine Gruppe damit so
-- viel wie allein plus den kleinen Bonus. "Gerade mitmachen" heißt: derselbe Job läuft und man hat in den
-- letzten AktivFenster Sekunden etwas darin getan (gepflückt, gehackt, geworfen ...).
Config.Gruppe = {
	MaxGroesse = 4, -- so viele Glibbs passen in eine Gruppe
	TeamBonus = 0.1, -- 10 % Extra auf jede geteilte Auszahlung
	AktivFenster = 90, -- Sekunden: so lange zählt man nach der letzten Job-Aktion als "macht mit"
	EinladungGueltig = 40, -- Sekunden: so lange kann man eine Einladung annehmen
	EinladenPause = 3, -- Sekunden zwischen zwei Einladungen desselben Spielers
}

-- Job: Beeren-Ernte am Beerenhof
-- Am Hofladen anfangen, im Beerenfeld die leuchtenden reifen Beeren in den Bauch pflücken und am
-- Hofladen abgeben. Wer umplumpst, verliert ein paar Beeren (im Feld werden dafür neue reif).
Config.Beeren = {
	Ziel = 8, -- so viele Beeren passen in den Bauch
	LohnProBeere = 6, -- Perlen pro abgegebener Beere
	VollBonus = 20, -- Extra-Perlen für einen vollen Bauch
	Verlust = 3, -- höchstens so viele Beeren fliegen beim Umplumpsen heraus
	MaxAbstand = 12, -- Studs: so nah muss man beim Pflücken und Abgeben an der Stelle stehen
}

-- Job: Angeln am Fischmarkt (FischJob.luau, Angelsteg hinter dem Fischmarkt in WorldBuilder.luau)
-- An der Theke des Fischmarkts "Angel holen", auf dem Angelsteg an einem der 4 Angelplätze die Angel
-- auswerfen und warten, bis der Schwimmer untertaucht: Dann schnell "Einholen". Zu früh verscheucht den
-- Fisch, zu spät ist er weg. Gefangene Fische landen im Bauch und werden an der Theke verkauft.
-- Eine Runde (5 Fische und zurück) dauert etwa eine Minute.
Config.Fisch = {
	Bauch = 5, -- so viele Fische passen in den Bauch
	VollBonus = 20, -- Extra-Perlen für einen vollen Bauch
	BissWarten = { 4, 8 }, -- Sekunden vom Auswerfen bis zum Biss (zufällig dazwischen)
	BissFenster = 1.5, -- Sekunden: so lange hat man nach dem Biss Zeit zum Einholen
	Verlust = 1, -- so viele Fische flutschen beim Umplumpsen heraus
	MaxAbstand = 12, -- Studs: so nah muss man an der Theke bzw. am Angelplatz stehen
	-- Die Fische: Preis in Perlen, Gewicht = wie oft er anbeißt (Summe egal)
	Arten = {
		{ id = "Sardine", name = "Glibbsardine", preis = 10, gewicht = 50, farbe = Color3.fromRGB(150, 200, 255) },
		{ id = "Barsch", name = "Wackelbarsch", preis = 14, gewicht = 30, farbe = Color3.fromRGB(255, 156, 96) },
		{ id = "Forelle", name = "Puddingforelle", preis = 20, gewicht = 15, farbe = Color3.fromRGB(246, 150, 190) },
		{
			id = "Goldkarpfen",
			name = "Goldener Gelee-Karpfen",
			preis = 50,
			gewicht = 5,
			farbe = Color3.fromRGB(255, 214, 96),
		},
	},
}

-- Job: Zeitungsrunde in Wackelhausen (ZeitungJob.luau)
-- Am Zeitungsständer des Kiosks anfangen, Zeitungen im Bogen in die Briefkästen von 6 Häusern werfen.
-- Eine Runde dauert etwa 30 bis 45 Sekunden (mit dem Rückweg zum Kiosk).
Config.Zeitung = {
	Ziele = 6, -- so viele Häuser bekommen in einer Runde eine Zeitung
	Zeitungen = 8, -- so viele Zeitungen sind in der Tasche (2 zum Danebenwerfen)
	LohnProZeitung = 6, -- Perlen pro zugestellter Zeitung
	VolltrefferBonus = 3, -- Extra-Perlen, wenn die Zeitung den Briefkasten selbst trifft
	RundenBonus = 12, -- Extra-Perlen, wenn alle Häuser ihre Zeitung haben
	MaxWeite = 32, -- Studs: bis zu dieser Entfernung hilft das Zielen (die Zeitung fliegt genau so weit)
	FreiWeite = 16, -- Studs: so weit fliegt eine Zeitung, wenn kein Briefkasten im Blick ist
	ZielKegel = 35, -- Grad: so weit neben der Blickrichtung findet die Zielhilfe noch einen Briefkasten
	NahRadius = 8, -- Studs: so nah an einem Briefkasten findet die Zielhilfe ihn in jeder Blickrichtung
	Zielhilfe = 0.6, -- 0 bis 1: so stark zieht die Zielhilfe die Zeitung zur Mitte des Briefkastens
	LieferRadius = 4.5, -- Studs: so nah am Briefkasten zählt eine gelandete Zeitung als zugestellt
	VolltrefferMinWeite = 5, -- Studs: aus dieser Entfernung muss man mindestens werfen für einen Volltreffer
	WurfPause = 0.5, -- Sekunden: so lange dauert es mindestens bis zum nächsten Wurf
	Verlust = 2, -- so viele Zeitungen fallen beim Umplumpsen höchstens aus der Tasche
	Liegezeit = 40, -- Sekunden: so lange bleibt eine Zeitung am Boden liegen
	SteckZeit = 25, -- Sekunden: so lange steckt eine zugestellte Zeitung im Briefkasten
	MaxAbstand = 12, -- Studs: so nah muss man beim Holen am Zeitungsständer stehen
}

-- Tasten-Parcours im Baumhausdorf (Tastenpfad.luau): über Brücken und schwebende Tasten bis zur Leertaste.
Config.Tasten = {
	Lohn = 40, -- Perlen im Ziel
	SchnellBonus = 20, -- Extra-Perlen, wenn man schneller war als SchnellUnter
	SchnellUnter = 75, -- Sekunden
	MinZeit = 20, -- Sekunden: schneller geht es ehrlich nicht (Schutz vor Teleport-Tricks)
	MaxZeit = 300, -- Sekunden: danach endet der Lauf
	Absturz = 7, -- Studs unter dem tiefsten Baumhaus-Deck: dann zurück zum letzten Baumhaus
}

-- Job: Holzfäller im Wackelwald (HolzJob.luau, Holzfäller-Lager in Zonen/Holzlager.luau)
-- Am Hackklotz die Axt nehmen: Dann läuft die Uhr (Dauer). Bis sie abläuft, so viele markierte Bäume wie
-- möglich umhacken und die Stämme zum Holzplatz tragen. Dort stapeln sie sich zur Pyramide 5-4-3-2-1
-- (15 Stämme). Wer in einer Runde 15 Stämme gestapelt hat, bekommt den Pyramiden-Bonus (bei 30 wieder).
-- Ist die Zeit um, verschwinden die eigenen Stämme vom Holzplatz.
-- Gefällte Bäume wachsen nach. Die Axt kann man in der Holzfäller-Hütte verbessern (Config.Werkzeuge.Axt).
Config.Holz = {
	Dauer = 180, -- Sekunden: so lange dauert eine Runde (Countdown ab dem Axt-Nehmen)
	LohnProStamm = 20, -- Perlen pro abgeladenem Stamm
	PyramideBonus = 100, -- Extra-Perlen, wenn man in einer Runde 15 Stämme gestapelt hat (wieder bei 30, 45 …)
	RekordBonus = 25, -- Extra-Perlen am Rundenende für einen neuen eigenen Rekord
	Haerte = 12, -- so viel hält ein Baum aus (jeder Hieb zieht den Schaden der Axt ab: alte Axt 12 Hiebe)
	TrageTempo = 0.8, -- mit einem Stamm auf der Schulter läuft man so viel langsamer (0,8 = 80 %)
	HackAbstand = 9, -- Studs: so nah muss man beim Hacken am Stamm stehen
	MaxAbstand = 12, -- Studs: so nah muss man beim Axt-Nehmen, Aufheben und Abladen sein
	BaumAbstandMin = 25, -- Studs: neue Bäume am liebsten so weit vom Holzplatz weg ...
	BaumAbstandMax = 55, -- ... und höchstens so weit
	FallDauer = 1.4, -- Sekunden, bis der Baum am Boden liegt
	Liegezeit = 45, -- Sekunden: so lange bleibt ein heruntergefallener Stamm liegen
	MinZeit = 1, -- Sekunden: so lange dauert ein Weg mindestens (Schutz vor Teleport-Tricks)
	StumpfZeit = 6, -- Sekunden: so lange steht nur der Stumpf
	WachsZeit = 15, -- Sekunden: so lange wächst das Bäumchen zum großen Baum (3 Stufen)
}

-- Job: Bergwerk am Puddingvulkan (BergbauJob.luau, Bergwerk in Zonen/Bergwerk.luau)
-- Am Hackenbrett Spitzhacke und Helm nehmen: Dann läuft die Uhr (Dauer). Bis sie abläuft, so viel Erz wie
-- möglich hauen und im Bauch zur Lore bringen. Härteres Erz braucht mehr Schläge (Haerte durch den Schaden
-- der Spitzhacke), bringt aber mehr. Die Kristallhöhle (Glitzerdom) öffnet sich erst, wenn man insgesamt
-- KristallAb Erze abgeladen hat (wird gespeichert). Die Spitzhacke kann man in der Schmiede vor dem
-- Bergwerk verbessern (Config.Werkzeuge.Hacke). Leere Adern wachsen nach.
Config.Erz = {
	Dauer = 180, -- Sekunden: so lange dauert eine Schicht (Countdown ab dem Hacke-Nehmen)
	Preise = { Kupfer = 12, Eisen = 16, Gold = 25, Kristall = 45 }, -- Perlen pro abgeladenem Erz
	Haerte = { Kupfer = 6, Eisen = 8, Gold = 11, Kristall = 14 }, -- so viel hält eine Ader aus
	Gewichte = { -- wie oft eine nachwachsende Ader welche Sorte wird (Summe egal)
		Gang = { Kupfer = 55, Eisen = 35, Gold = 10 }, -- Hauptstollen, Erzgang und Nordstollen
		Tiefe = { Kupfer = 25, Eisen = 45, Gold = 30 }, -- Tiefe Kammer (weiter weg, mehr wert)
		Halle = { Gold = 30, Kristall = 70 }, -- Kristallhöhle (Glitzerdom): fast nur Gelee-Kristalle
	},
	KristallAb = 20, -- so viele Erze muss man insgesamt abgeladen haben, dann öffnet sich die Kristallhöhle
	RekordBonus = 25, -- Extra-Perlen am Schichtende für einen neuen eigenen Rekord
	Bauch = 3, -- so viele Erzbrocken passen in den Bauch
	HauAbstand = 9, -- Studs: so nah muss man beim Hauen an der Ader stehen
	MaxAbstand = 12, -- Studs: so nah muss man beim Hacke-Nehmen und Abladen sein
	Auswahl = 3, -- die neue Ader ist zufällig eine der so vielen nächsten freien Adern
	NachwachsZeit = 15, -- Sekunden von der leeren Ader bis wieder bereit (1/5 leer, dann 3 Stufen Wachsen)
	LoreVoll = 12, -- so viele Brocken passen in die Lore; ist sie voll, fährt sie zum Auskippen hinaus
	FahrtDauer = 6, -- Sekunden: Lore rollt hinaus, kippt aus und rollt zurück (nur zum Ansehen)
	FahrtPause = 30, -- Sekunden: am Schichtende fährt die Lore nur, wenn die letzte Fahrt so lange her ist
}

-- Werkzeuge, die man mit Perlen verbessert: Axt (Holzfäller-Hütte) und Spitzhacke (Schmiede am Bergwerk).
-- Stufe 0 ist das Werkzeug, mit dem jeder anfängt (erster Eintrag), danach kommen die Stufen 1 bis 4.
--   schaden = so viel zieht ein Hieb von der Härte ab (Hiebe = Härte / Schaden, aufgerundet)
--   pause   = Sekunden zwischen zwei Hieben (schnellere zählen nicht; das Werkzeug schwingt so oft)
--   preis   = Perlen für diese Stufe
--   farbe   = Farbe der Schneide bzw. des Hacken-Kopfs
-- Die Stufen werden gespeichert (PlayerData: Werkzeuge).
Config.Werkzeuge = {
	Axt = {
		{ name = "Alte Axt", schaden = 1, pause = 0.45, preis = 0, farbe = Color3.fromRGB(170, 176, 186) },
		{ name = "Scharfe Axt", schaden = 1.5, pause = 0.38, preis = 200, farbe = Color3.fromRGB(214, 222, 236) },
		{ name = "Stahl-Axt", schaden = 2, pause = 0.32, preis = 500, farbe = Color3.fromRGB(150, 196, 255) },
		{ name = "Gold-Axt", schaden = 3, pause = 0.27, preis = 1000, farbe = Color3.fromRGB(255, 210, 70) },
		{ name = "Gelee-Axt", schaden = 4, pause = 0.22, preis = 2000, farbe = Color3.fromRGB(255, 120, 210) },
	},
	Hacke = {
		{ name = "Alte Spitzhacke", schaden = 1, pause = 0.45, preis = 0, farbe = Color3.fromRGB(150, 160, 184) },
		{
			name = "Scharfe Spitzhacke",
			schaden = 1.5,
			pause = 0.38,
			preis = 200,
			farbe = Color3.fromRGB(214, 222, 236),
		},
		{ name = "Stahl-Spitzhacke", schaden = 2, pause = 0.32, preis = 500, farbe = Color3.fromRGB(150, 196, 255) },
		{ name = "Gold-Spitzhacke", schaden = 3, pause = 0.27, preis = 1000, farbe = Color3.fromRGB(255, 210, 70) },
		{ name = "Gelee-Spitzhacke", schaden = 4, pause = 0.22, preis = 2000, farbe = Color3.fromRGB(255, 120, 210) },
	},
}

-- Umfallen (Ragdoll)
Config.Ragdoll = {
	Dauer = 2.5, -- Sekunden am Boden
	Abklingzeit = 1, -- Sekunden nach dem Aufstehen, bevor man wieder umfallen kann
	HarteLandung = 70, -- Fallgeschwindigkeit (Studs/s), ab der man beim Landen umplumpst
}

-- Fähigkeiten: Grundwerte ohne Upgrades (WalkSpeed, JumpHeight)
Config.Basis = { Tempo = 16, Sprung = 7.2 }

-- Fähigkeiten, die man verbessern kann. Reihenfolge = Anzeige im Shop.
-- proStufe: so viel kommt pro Stufe dazu (Tempo: WalkSpeed, Sprung: JumpHeight, Gummi: Landeschwelle)
Config.Faehigkeiten = {
	{ id = "Tempo", name = "Tempo", beschreibung = "Schneller laufen", maxStufe = 5, proStufe = 2 },
	{ id = "Sprung", name = "Sprungkraft", beschreibung = "Höher springen", maxStufe = 5, proStufe = 1.2 },
	{
		id = "Gummi",
		name = "Gummi-Körper",
		beschreibung = "Seltener umplumpsen, Pakete bleiben öfter im Bauch",
		maxStufe = 5,
		proStufe = 15,
	},
}

-- Perlen-Preis für Stufe 1..5
Config.UpgradePreise = { 100, 250, 500, 900, 1500 }

-- Pro Stufe Gummi-Körper: Chance, dass das Paket beim Umplumpsen im Bauch bleibt
Config.GummiHalteChance = 0.15

-- Startziele für neue Spieler (Startziele.luau): eine kleine Karte rechts oben führt durch die ersten Minuten.
--   1. Job annehmen (Navi führt zur Post, dort startet der Bauch-Kurier)
--   2. Ersten Lohn verdienen -> Willkommensbonus
--   3. Perlen für das erste Auto sparen (Fortschrittsbalken; ohne Autohaus: für das erste Upgrade)
--   4. Das Auto im Autohaus kaufen (ohne Autohaus: eine Fähigkeit im Shop verbessern)
-- Danach (oder nach ✕) kommt die Karte nie wieder (gespeichert im Fortschritt "Startziele").
Config.Startziele = {
	Aktiv = true,
	Willkommensbonus = 100, -- Perlen nach dem ersten Lohn, damit das erste Auto in etwa 3 Minuten erreichbar ist
	AutoPreis = 300, -- nur falls das Autohaus seinen Preis nicht selbst nennt
	AutoName = "Tröpfchen", -- nur falls das Autohaus keinen Namen nennt
}

-- Eigenes Zuhause in der Glibbwiese (Zuhause.luau, Zonen/Glibbwiese.luau): jeder Spieler bekommt ein
-- Grundstück mit Haus. Ausbauen an der Haustür (E), Farbe wechseln (F). Stufe 1 gibt es gratis.
Config.Zuhause = {
	Aktiv = true,
	Stufen = {
		{ name = "Hütte", preis = 0 },
		{ name = "Häuschen", preis = 1500 },
		{ name = "Villa", preis = 6000 },
	},
}

-- Tagesgeschenk im eigenen Briefkasten (Zuhause.luau): Perlen für Tag 1..7 einer Serie (danach wieder Tag 1).
-- Wer einen Tag auslässt, fängt wieder bei Tag 1 an.
Config.Tagesgeschenk = {
	Perlen = { 50, 75, 100, 125, 150, 200, 300 },
}

-- Robux-Artikel. 0 = noch nicht eingerichtet (in Studio wird der Kauf dann nur simuliert).
-- Die IDs gibt es auf create.roblox.com bei deinem Spiel unter "Monetarisierung".
Config.Robux = {
	TurboPassId = 0, -- Game Pass "Turbo-Glibb"
	TurboBonus = 4, -- + WalkSpeed dauerhaft
	BoosterProduktId = 0, -- Developer Product "Speed-Booster"
	BoosterSekunden = 600,
	BoosterBonus = 8, -- + WalkSpeed während der Booster läuft
	UpgradeProduktIds = { Tempo = 0, Sprung = 0, Gummi = 0 }, -- Developer Products "+1 Stufe"
}

-- Startmusik (Startmusik.luau): läuft einmal, wenn man ins Spiel kommt (nicht nach jeder Fährfahrt).
-- StartmusikId = die Audio-ID aus dem Creator Hub (create.roblox.com > Creations > Audio). 0 = keine Musik.
Config.Musik = {
	StartmusikId = 124895855731568, -- "jelly-harbor-startmusik" (hochgeladen 2026-12-05)
	Lautstaerke = 0.5, -- 0 = stumm, 1 = voll
	Einblenden = 1.5, -- Sekunden bis zur vollen Lautstärke
	Ausblenden = 2.5, -- Sekunden zum leisen Ausklingen (beim Stummschalten oder am Ende)
	HoechstensSekunden = 90, -- spätestens dann ausblenden, auch wenn das Stück länger ist
}

-- Hochgeladene Klänge (Klaenge.luau). 0 = den eingebauten Ersatz nehmen.
-- AxtHiebId: Axt trifft Holz (Holzfäller). Eine Audio-ID aus Studio (Toolbox > Audio, z. B. "wood chop")
-- oder aus dem Creator Hub. Klänge, die man nicht selbst hochgeladen hat, müssen öffentlich sein.
Config.Klaenge = {
	AxtHiebId = 9113225986, -- "Axe Impact Giant Thuddy Hits On Wood Floor 5" (Pro Sound Effects, Toolbox)
	AxtHiebBis = 0.35, -- Sekunden: nur so viel vom Klang spielen (0 = ganz), falls er mehrere Schläge enthält
}

-- Ein kompletter Tag (Tag und Nacht) dauert so viele Sekunden
Config.TagLaenge = 20 * 60

-- Gleitschirm-Start auf dem Puddingvulkan (Gleitschirm.luau, Rampe in Zonen/Puddingvulkan.luau, Fliegen im
-- Client Gleitschirm.luau): An der Rampe einen Schirm leihen, dann gleitet der Glibb von der Startkante ins Tal.
-- Gelenkt wird wie beim Laufen (Stick am Handy, W A S D oder Pfeiltasten am PC): Der Schirm dreht sich langsam
-- in die gedrückte Richtung. Ohne Eingabe fliegt er geradeaus. Landen kann man überall: Der Flug endet, sobald
-- der Boden oder das Wasser nah ist oder man irgendwo anstößt.
Config.Gleitschirm = {
	Preis = 100, -- Perlen pro Flug (abgezogen erst, wenn der Flug wirklich startet)
	Tempo = 36, -- Studs/s vorwärts (Laufen: 16)
	Sinken = 7, -- Studs/s nach unten: vom Gipfel etwa 30 Sekunden und 1000 Studs weit (bis zur Stadt)
	Drehen = 70, -- Grad pro Sekunde, so schnell dreht der Schirm höchstens
	MaxFlug = 150, -- Sekunden: spätestens dann endet ein Flug (Sicherung)
}

-- Schatzsuche auf den Inseln (Schatzsuche.luau): Mit dem Inselboot vom Hafen zu den Inseln fahren, dort mit dem
-- Metalldetektor suchen. Je näher man einem versteckten Schatz kommt, desto schneller piept er. Steht man direkt
-- darüber, taucht eine Schatzkiste aus dem Sand auf. Jeder Glibb hat auf jeder Insel seine eigenen Schätze.
Config.Schatz = {
	DetektorPreis = 150, -- Perlen für den Metalldetektor (einmal kaufen, bleibt gespeichert)
	Lohn = 50, -- Perlen pro gefundener Schatzkiste
	FundRadius = 3.2, -- Studs: so nah (waagrecht) muss man über dem Schatz stehen
	Reichweite = 45, -- Studs: ab hier piept der Detektor
	ProInsel = 2, -- so viele Schätze liegen höchstens auf einer Insel (je Glibb)
	Nachschub = 600, -- Sekunden: ist eine Insel leer, liegen danach dort wieder neue Schätze
	MinAbstand = 22, -- Studs: so weit liegen die Schätze einer Insel mindestens auseinander
}

-- Cocktailbar auf der Palmeninsel (Cocktailbar.luau): Beim Barkeeper-Glibb an der Strandbar einen Cocktail
-- bestellen. Der Glibb hält das Glas eine Weile in der Hand und hat dann für Dauer Sekunden einen Effekt.
Config.Cocktails = {
	Dauer = 60, -- Sekunden: so lange hält der Effekt
	TrinkZeit = 20, -- Sekunden: so lange hält der Glibb das Glas, dann ist es leer
	Karte = {
		{
			id = "Kokos",
			name = "Kokos-Wolke",
			preis = 15,
			farbe = Color3.fromRGB(250, 246, 236),
			text = "weiße Wölkchen",
		},
		{
			id = "Mango",
			name = "Mango-Sonne",
			preis = 20,
			farbe = Color3.fromRGB(255, 170, 50),
			text = "goldenes Funkeln",
		},
		{
			id = "Beere",
			name = "Beeren-Blubber",
			preis = 25,
			farbe = Color3.fromRGB(230, 70, 130),
			text = "rosa Blubberblasen",
		},
		{
			id = "Minze",
			name = "Minz-Glitzer",
			preis = 30,
			farbe = Color3.fromRGB(110, 230, 180),
			text = "der Glibb leuchtet",
		},
		{
			id = "Regenbogen",
			name = "Regenbogen-Traum",
			preis = 50,
			farbe = Color3.fromRGB(150, 120, 255),
			text = "Regenbogen-Funken",
		},
	},
}

-- Eisdiele "Glibberino" am Strand der Perlenbucht (Leckereien.luau): Eis gegen Perlen. Der Glibb hält die Tüte
-- EssZeit Sekunden (die Kugeln werden weniger) und glitzert Dauer Sekunden mit kühlen Eiskristallen.
Config.Eis = {
	Dauer = 30,
	TrinkZeit = 15, -- Sekunden: so lange hält der Glibb die Tüte
	Karte = {
		{
			id = "Erdbeer",
			name = "Erdbeer-Wackel",
			preis = 5,
			kugeln = 1,
			farbe = Color3.fromRGB(255, 140, 170),
			text = "1 Kugel Erdbeere",
		},
		{
			id = "Schoko",
			name = "Schoko-Schlotz",
			preis = 5,
			kugeln = 1,
			farbe = Color3.fromRGB(130, 82, 56),
			text = "1 Kugel Schokolade",
		},
		{
			id = "Vanille",
			name = "Vanille-Wolke",
			preis = 5,
			kugeln = 1,
			farbe = Color3.fromRGB(255, 240, 196),
			text = "1 Kugel Vanille",
		},
		{
			id = "Minze",
			name = "Minz-Blubb",
			preis = 8,
			kugeln = 2,
			farbe = Color3.fromRGB(150, 230, 200),
			farben = { Color3.fromRGB(150, 230, 200), Color3.fromRGB(130, 82, 56) },
			text = "2 Kugeln Minze und Schoko",
		},
		{
			id = "Turm",
			name = "Glibberino-Turm",
			preis = 12,
			kugeln = 3,
			farbe = Color3.fromRGB(255, 140, 170),
			farben = { Color3.fromRGB(255, 140, 170), Color3.fromRGB(150, 230, 200), Color3.fromRGB(255, 240, 196) },
			text = "3 Kugeln: Erdbeere, Minze, Vanille",
		},
	},
}

-- Lobby: Alle landen zuerst am Fähranleger "Wackelkai". Wer in eine Fähre steigt, fährt mit seiner
-- Gruppe in ein eigenes Spiel. In Studio wird die Fahrt nur nachgespielt (echte Teleports gibt es
-- erst im veröffentlichten Spiel).
-- Seit 2026-12-04 aus: Neue Spieler sollen sofort in der Stadt loslegen und Freunde jederzeit nachkommen
-- können (Roblox misst, wer in der ersten Minute wieder geht). Mit true kommt die Lobby wieder.
Config.Lobby = {
	Aktiv = false, -- false = keine Lobby, alle landen direkt in der Stadt
	InStudio = false, -- false = beim Testen in Studio die Lobby überspringen
	MaxSpieler = 5, -- so viele Glibbs passen auf eine Fähre und in ein Spiel
	Faehren = 3, -- Anzahl der Fähren am Anleger
	Wartezeit = 20, -- Sekunden vom ersten Einsteigen bis zum Ablegen
	WartezeitVoll = 5, -- Sekunden bis zum Ablegen, sobald die Fähre voll ist
	FahrtDauer = 20, -- so lange ist eine Fähre unterwegs, bevor sie wieder anlegt
}

return Config
