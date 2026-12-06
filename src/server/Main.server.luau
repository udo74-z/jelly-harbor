-- Startpunkt auf dem Server: legt fest, was für ein Server das ist, baut die passende Welt und startet
-- alle Systeme.
--
-- Es gibt drei Modi (siehe Shared/Spielmodus.luau):
--   "Lobby"  : öffentlicher Server im veröffentlichten Spiel. Nur der Fähranleger "Wackelkai", keine Welt.
--              Wer in eine Fähre steigt, fährt mit seiner Gruppe (höchstens 5) in ein eigenes Spiel.
--   "Spiel"  : eigener Server einer Fähren-Gruppe (oder Lobby ausgeschaltet). Die ganze Welt, dazu der
--              Rückfahrt-Anleger im Stadthafen.
--   "Studio" : Test in Roblox Studio. Welt und Lobby, die Fährfahrt wird nur nachgespielt.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Spielmodus = require(ReplicatedStorage.Shared.Spielmodus)

local Atmosphaere = require(script.Parent.Atmosphaere)
local Autohaus = require(script.Parent.Autohaus)
local BeerenJob = require(script.Parent.BeerenJob)
local BergbauJob = require(script.Parent.BergbauJob)
local Bewohner = require(script.Parent.Bewohner)
local CourierJob = require(script.Parent.CourierJob)
local Fahrgeschaefte = require(script.Parent.Fahrgeschaefte)
local Faehigkeiten = require(script.Parent.Faehigkeiten)
local Fahrzeuge = require(script.Parent.Fahrzeuge)
local FischJob = require(script.Parent.FischJob)
local Glibb = require(script.Parent.Glibb)
local Gruppe = require(script.Parent.Gruppe)
local Gleitschirm = require(script.Parent.Gleitschirm)
local HolzJob = require(script.Parent.HolzJob)
local Inselboot = require(script.Parent.Inselboot)
local Jobs = require(script.Parent.Jobs)
local KistenJob = require(script.Parent.KistenJob)
local LieferJob = require(script.Parent.LieferJob)
local Kleiderschrank = require(script.Parent.Kleiderschrank)
local Lobby = require(script.Parent.Lobby)
local LobbyBau = require(script.Parent.LobbyBau)
local PlayerData = require(script.Parent.PlayerData)
local Rennen = require(script.Parent.Rennen)
local Ragdoll = require(script.Parent.Ragdoll)
local Schatzsuche = require(script.Parent.Schatzsuche)
local Leckereien = require(script.Parent.Leckereien)
local Shop = require(script.Parent.Shop)
local Startziele = require(script.Parent.Startziele)
local Zuhause = require(script.Parent.Zuhause)
local Tastenpfad = require(script.Parent.Tastenpfad)
local Ueberraschungen = require(script.Parent.Ueberraschungen)
local Werkzeuge = require(script.Parent.Werkzeuge)
local WorldBuilder = require(script.Parent.WorldBuilder)
local ZeitungJob = require(script.Parent.ZeitungJob)

local LOBBY_BEWOHNER = 4 -- so viele Glibbs bummeln über den Wackelkai

-- Startet ein System. Ein Fehler wird gemeldet, hält aber die anderen Systeme nicht auf.
local function starte(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[Jelly Harbor] " .. name .. " konnte nicht starten: " .. tostring(fehler))
	end
end

-- Welcher Modus? Muss ganz am Anfang feststehen, die Clients richten sich danach.
local modus = Spielmodus.festlegen()

-- Kommunikation zwischen Server und Client ("Klang": Job-Geräusche für einen Spieler, siehe Jobs.klang)
local REMOTE_NAMEN = {
	"Ragdoll",
	"RagdollAnfrage",
	"Meldung",
	"ShopAktion",
	"ShopOeffnen",
	"Lobby",
	"Klang",
	"ZeitungWurf", -- Zeitungsrunde: Client wirft (ZeitungUi.luau -> ZeitungJob.luau)
	"ZeitungFlug", -- Zeitungsrunde: alle Clients zeigen die fliegende Zeitung
	"Inselboot", -- Inselboot: Ziel wählen oder aussteigen (Client -> Inselboot.luau)
	"Schatz", -- Schatzsuche: Lage der eigenen Schätze (Schatzsuche.luau -> Client)
	"Kleiderschrank", -- Kleidung kaufen und anziehen (KleiderschrankUi.luau <-> Kleiderschrank.luau)
	"Leckerei", -- Cocktailbar und Eisdiele: Karte zeigen (Server -> Client) und bestellen (Client -> Leckereien.luau)
	"Fahrzeug", -- Fahren: Hupe und Aussteigen (Client/Fahren.luau -> Fahrzeuge.luau)
	"Autohaus", -- Autohaus: kaufen, holen, wegstellen, Lackfarbe (Client/Autohaus.luau -> Autohaus.luau)
	"Rennen", -- Rennbahn: Ergebnis eines Rennens (Rennen.luau -> Client/Rennen.luau)
	"Gleitschirm", -- Gleitschirm vom Puddingvulkan: Start/Ende (Gleitschirm.luau <-> Client Gleitschirm.luau)
	"Startziel", -- Startziele für neue Spieler: ✕ gedrückt (Client -> Startziele.luau)
	"Gruppe", -- Gruppen: einladen, annehmen, verlassen, Mitmachen-Hinweis (Client/GruppeUi.luau <-> Gruppe.luau)
}
local ordner = Instance.new("Folder")
ordner.Name = "Remotes"
local remotes = {}
for _, name in REMOTE_NAMEN do
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = ordner
	remotes[name] = r
end
ordner.Parent = ReplicatedStorage

-- Die Welt (Stadt und Festland) gibt es überall außer in der Lobby. Sie wird zuerst gebaut, ohne sie
-- ergeben die Jobs keinen Sinn. (WorldBuilder leert dabei das Gelände, darum kommt die Lobby danach.)
local welt = if modus ~= "Lobby" then WorldBuilder.bauen() else nil

-- Die Lobby-Szene (Wackelkai): in der Lobby und in Studio. In der Lobby mit eigenem Spawn.
local lobby = nil
if modus ~= "Spiel" then
	local ok, ergebnis = pcall(LobbyBau.bauen, { mitSpawn = modus == "Lobby" })
	if ok and type(ergebnis) == "table" then
		lobby = ergebnis
	else
		warn("[Jelly Harbor] Lobby konnte nicht gebaut werden: " .. tostring(ergebnis))
		local rest = Workspace:FindFirstChild("Lobby")
		if rest then
			rest:Destroy()
		end
		if modus == "Lobby" then
			-- Ohne Lobby gäbe es hier nichts zum Draufstehen: dann wird dieser Server ein normales Spiel
			modus = "Spiel"
			Workspace:SetAttribute("Spielmodus", modus)
			welt = WorldBuilder.bauen()
		end
	end
end

starte("Atmosphaere", Atmosphaere.init)
starte("PlayerData", function()
	-- In der Lobby wird nur gelesen (Perlen anzeigen), gespeichert wird nur im Spiel
	PlayerData.init({ nurLesen = modus == "Lobby" })
end)
starte("Ragdoll", function()
	Ragdoll.init(remotes)
	Glibb.beimSpawnen(function(_player, character)
		Ragdoll.vorbereiten(character)
	end)
end)
starte("Faehigkeiten", function()
	Faehigkeiten.init(remotes, Glibb)
end)
if welt then
	-- Gruppen mit Freunden auf dem Server (Teamkasse, Mitmachen, Mithelfen bei Holz, Erz und Liefern)
	starte("Gruppe", function()
		Gruppe.init(remotes)
	end)
	starte("CourierJob", function()
		CourierJob.init(welt, remotes, Glibb)
	end)
	-- Die Festland-Jobs warten selbst auf ihre Stellen (das Festland kommt erst später)
	starte("KistenJob", function()
		KistenJob.init(welt, remotes, Glibb)
	end)
	starte("BeerenJob", function()
		BeerenJob.init(welt, remotes, Glibb)
	end)
	-- Angeln am Fischmarkt (Theke und Angelsteg baut WorldBuilder)
	starte("FischJob", function()
		FischJob.init(welt, remotes, Glibb)
	end)
	starte("HolzJob", function()
		HolzJob.init(welt, remotes, Glibb)
	end)
	starte("BergbauJob", function()
		BergbauJob.init(welt, remotes, Glibb)
	end)
	-- Tasten-Parcours über die Baumhausbrücken (Zonen/Wackelwald.luau baut die Tasten)
	starte("Tastenpfad", function()
		Tastenpfad.init(remotes)
	end)
	-- Inselboot vom Stadthafen zu den Inseln, Metalldetektor-Bude und Schatzsuche auf den Inseln
	starte("Inselboot", function()
		Inselboot.init(welt, remotes)
	end)
	starte("Schatzsuche", function()
		Schatzsuche.init(welt, remotes)
	end)
	-- Mitfahren im Riesenrad und im Karussell (die Sitze baut Zonen/Perlenbucht.luau)
	starte("Fahrgeschaefte", Fahrgeschaefte.init)
	-- Gleitschirm-Start am Kraterrand des Puddingvulkans (die Rampe baut Zonen/Puddingvulkan.luau)
	starte("Gleitschirm", function()
		Gleitschirm.init(remotes)
	end)
	-- Cocktailbar an der Strandbar der Palmeninsel und Eisdiele am Strand (die Zonen bauen die Stände)
	starte("Leckereien", function()
		Leckereien.init(remotes, Glibb)
	end)
	-- Fahrbare Autos und das Autohaus (Kaufen, "Meine Autos")
	starte("Fahrzeuge", function()
		Jobs.init(remotes)
		Fahrzeuge.init(remotes)
	end)
	starte("Autohaus", function()
		Autohaus.init(welt, remotes)
	end)
	-- Gelee-Lieferjob mit dem Gelee-Express (braucht Fahrzeuge und die Kisten-Schicht)
	starte("LieferJob", function()
		LieferJob.init(welt, remotes, Glibb)
	end)
	-- Rennbahn für Beschleunigungsrennen (die Bahn baut Zonen/Rennstrecke.luau)
	starte("Rennen", function()
		Rennen.init(remotes)
	end)
	-- Werkbänke für Axt und Spitzhacke (Holzfäller-Hütte, Schmiede am Bergwerk), Rekorde und Zähler
	starte("Werkzeuge", Werkzeuge.init)
	starte("Shop", function()
		Shop.init(welt, remotes)
	end)
	-- Kleiderschrank (Taste K): Kleidung, Gelee-Sorten und Gesichter für Perlen
	starte("Kleiderschrank", function()
		Kleiderschrank.init(remotes, Glibb)
	end)
	-- Zielkarte für neue Spieler: erster Job, erster Lohn mit Willkommensbonus, erstes Auto
	starte("Startziele", function()
		Startziele.init(remotes)
	end)
	-- Eigenes Haus in der Glibbwiese (wartet selbst, bis das Festland die Siedlung gebaut hat)
	starte("Zuhause", Zuhause.init)
	-- Gimmicks und Eastereggs: goldene Bohnen, Wunschbrunnen, Trampolin, Muscheln, geheimer Knopf
	-- (warten selbst, bis die Natur steht)
	starte("Ueberraschungen", function()
		Ueberraschungen.init(remotes)
	end)
	starte("Bewohner", function()
		Bewohner.init(welt, Glibb, Ragdoll)
	end)
	-- Die Zeitungsrunde bekommt das Bewohner-Modul (eine Zeitung kann einen Nachbarn umplumpsen lassen)
	starte("ZeitungJob", function()
		ZeitungJob.init(welt, remotes, Glibb, Bewohner)
	end)
end
if lobby then
	if modus == "Lobby" then
		-- In der Lobby trägt jeder seine Sachen, kaufen geht nur im Spiel
		starte("Kleiderschrank", function()
			Kleiderschrank.nurAnzeigen(Glibb)
		end)
		starte("Bewohner", function()
			Bewohner.init({
				Ordner = lobby.Ordner,
				Wegpunkte = lobby.Wegpunkte,
				BewohnerAnzahl = LOBBY_BEWOHNER,
				BewohnerGruppe = "Lobby",
			}, Glibb, Ragdoll)
		end)
	else
		starte("Bewohner Lobby", function()
			Bewohner.weitereGruppe(lobby.Wegpunkte, LOBBY_BEWOHNER, "Lobby", true)
		end)
	end
end
-- Fähren, Fahrt ins eigene Spiel, Rückfahrt, höchstens 5 Glibbs pro Spiel
starte("Lobby", function()
	Lobby.init({ modus = modus, remotes = remotes, lobby = lobby, welt = welt, PlayerData = PlayerData })
end)
Glibb.init() -- zuletzt, damit beim ersten Spawn alles bereit ist

-- Das Festland (Straßen, Orte, Gelände, Natur) entsteht im Hintergrund, während schon gespielt wird.
-- Sobald die Orte stehen, bekommen der Kurier-Job und die Bewohner ihre neuen Ziele und Wege.
if welt then
	starte("Festland", function()
		local Festland = require(script.Parent.Festland)
		Festland.starte(welt, function(festland)
			starte("Festland-Briefkästen", function()
				CourierJob.briefkaestenHinzufuegen(festland.Briefkaesten)
			end)
			-- Die Bewohner der Orte kommen erst, wenn das Gelände unter ihren Wegen liegt
			task.spawn(function()
				Festland.warteAufGelaende(240)
				for _, gruppe in festland.Bewohnergruppen do
					starte("Bewohner " .. gruppe.name, function()
						Bewohner.weitereGruppe(gruppe.punkte, gruppe.anzahl, gruppe.name)
					end)
				end
			end)
		end)
	end)
end

print("[Jelly Harbor] Server bereit (" .. modus .. ")")
