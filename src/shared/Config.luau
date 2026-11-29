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
Config.HausFarben = {
	Color3.fromRGB(255, 183, 178), -- Lachs
	Color3.fromRGB(255, 218, 158), -- Aprikose
	Color3.fromRGB(181, 234, 215), -- Mint
	Color3.fromRGB(199, 206, 234), -- Flieder
	Color3.fromRGB(255, 241, 168), -- Vanille
	Color3.fromRGB(178, 221, 247), -- Himmelblau
	Color3.fromRGB(226, 194, 255), -- Lavendel
	Color3.fromRGB(204, 238, 170), -- Pistazie
}

Config.DachFarben = {
	Color3.fromRGB(214, 96, 86),
	Color3.fromRGB(86, 120, 170),
	Color3.fromRGB(110, 160, 120),
	Color3.fromRGB(170, 110, 160),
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

-- Ein kompletter Tag (Tag und Nacht) dauert so viele Sekunden
Config.TagLaenge = 20 * 60

-- Lobby: Alle landen zuerst am Fähranleger "Wackelkai". Wer in eine Fähre steigt, fährt mit seiner
-- Gruppe in ein eigenes Spiel. In Studio wird die Fahrt nur nachgespielt (echte Teleports gibt es
-- erst im veröffentlichten Spiel).
Config.Lobby = {
	Aktiv = true, -- false = keine Lobby, alle landen direkt in der Stadt
	InStudio = true, -- false = beim Testen in Studio die Lobby überspringen
	MaxSpieler = 5, -- so viele Glibbs passen auf eine Fähre und in ein Spiel
	Faehren = 3, -- Anzahl der Fähren am Anleger
	Wartezeit = 20, -- Sekunden vom ersten Einsteigen bis zum Ablegen
	WartezeitVoll = 5, -- Sekunden bis zum Ablegen, sobald die Fähre voll ist
	FahrtDauer = 20, -- so lange ist eine Fähre unterwegs, bevor sie wieder anlegt
}

return Config
