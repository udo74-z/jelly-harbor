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
	BonusZeit = 90, -- Sekunden für den Tempo-Bonus
}

-- Umfallen (Ragdoll)
Config.Ragdoll = {
	Dauer = 2.5, -- Sekunden am Boden
	Abklingzeit = 1, -- Sekunden nach dem Aufstehen, bevor man wieder umfallen kann
	HarteLandung = 70, -- Fallgeschwindigkeit (Studs/s), ab der man beim Landen umplumpst
}

-- Ein kompletter Tag (Tag und Nacht) dauert so viele Sekunden
Config.TagLaenge = 20 * 60

return Config
