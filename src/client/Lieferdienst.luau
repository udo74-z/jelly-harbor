-- Lieferdienst: Beim Gelee-Lieferjob (Server/LieferJob.luau) startet die Navigation zum Job-Ziel von
-- selbst, sobald es eins gibt. Mit dem Lieferwagen quer über die Insel hilft das mehr als die Ziel-Marke.
-- Beim Annehmen ersetzt sie ein altes Ziel (z. B. die Zielkarte "Hinführen" zur Post). Danach bleibt eine
-- laufende Navigation (selbst gewählt oder zum Job-Ziel); wer sie mit ✕ beendet, bekommt sie bei der
-- nächsten Adresse wieder.

local Players = game:GetService("Players")

local Navi = require(script.Parent.Navi)

local Lieferdienst = {}

local ART = "Liefer" -- JobArt des Gelee-Lieferjobs
local spieler = Players.LocalPlayer
local geplant = false
local warImJob = false -- lief beim letzten Prüfen schon der Lieferjob?

local function pruefen()
	geplant = false
	if spieler:GetAttribute("JobArt") ~= ART then
		warImJob = false
		return
	end
	if typeof(spieler:GetAttribute("JobZielPos")) ~= "Vector3" then
		return
	end
	local neuImJob = not warImJob
	warImJob = true
	local ok, ziel = pcall(Navi.ziel)
	if not ok then
		return
	end
	-- Gerade angenommen: altes Ziel ersetzen. Sonst nur, wenn keine Navigation läuft.
	if ziel ~= nil and (not neuImJob or ziel.art == "JobZiel") then
		return
	end
	local name = spieler:GetAttribute("JobZielName")
	local symbol = spieler:GetAttribute("JobSymbol")
	pcall(Navi.setzeZiel, {
		art = "JobZiel",
		name = if type(name) == "string" and name ~= "" then name else "Lieferadresse",
		symbol = if type(symbol) == "string" and symbol ~= "" then symbol else "🍮",
	})
end

-- Attribute kommen nacheinander an: kurz warten, dann einmal prüfen
local function spaeter()
	if geplant then
		return
	end
	geplant = true
	task.delay(0.3, pruefen)
end

function Lieferdienst.start()
	spieler:GetAttributeChangedSignal("JobArt"):Connect(spaeter)
	spieler:GetAttributeChangedSignal("JobZielPos"):Connect(spaeter)
	spaeter()
end

return Lieferdienst
