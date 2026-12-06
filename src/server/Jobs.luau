-- Gemeinsame Helfer für alle Jobs (Bauch-Kurier, Kisten-Schicht, Beeren-Ernte, Zeitungsrunde, Holzfäller,
-- Bergwerk, Angeln, Gelee-Lieferjob)
--
-- 1. Ein Job pro Spieler: Wer schon einen Job hat und einen anderen anfängt, bekommt zuerst nur eine
--    Warnung. Drückt er innerhalb von 6 Sekunden nochmal, wird der alte Job beendet und der neue
--    beginnt. Der laufende Job steht im Spieler-Attribut JobArt (z. B. "Kurier").
-- 2. Kleine Helfer, die jeder Job braucht: Meldung, Hinweis-Text, Ziel-Anzeige, Bauch-Fenster,
--    Prompts nur für den Besitzer, schnellstes ehrliches Lauftempo und die Klang-Signale.
--
-- Spieler-Attribute für den Client (Hud.luau, Karte.luau):
--   JobArt      (string)  welcher Job gerade läuft
--   JobHinweis  (string)  Text oben in der Mitte
--   JobZiel     (number)  Hausnummer (nur Kurier)
--   JobZielPos  (Vector3) Zielmarke in der Welt, Randpfeil und Stecknadel auf der Karte
--   JobZielName (string)  Text auf der Zielmarke, z. B. "Laderampe" (sonst "Haus N" bzw. "Ziel")
--   JobSymbol   (string)  Emoji in der Zielmarke, z. B. "📦" (sonst "📮")
--   JobEnde     (number)  Serverzeit, zu der die Runde endet (Jobs mit Countdown: Holzfäller, Bergwerk);
--                         Hud.luau zeigt daraus die Uhr

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local Jobs = {}

-- Tag für Prompts, die nur ihr Besitzer sehen soll (Hud.luau blendet fremde aus)
Jobs.TAG_BESITZER_PROMPT = "BesitzerPrompt"
-- Tag für Prompts, die der Client je nach laufendem Job ein- oder ausblendet (Attribute NurBeiJob
-- und NichtBeiJob, siehe Jobs.jobPrompt)
Jobs.TAG_JOB_PROMPT = "JobStatusPrompt"

local WECHSEL_ZEIT = 6 -- Sekunden: so lange gilt die Warnung, danach muss man wieder zweimal drücken
-- Solange etwas im Bauch steckt, werden Bauch- und Brust-Hülle so durchsichtig, damit man es sieht
local BAUCH_FENSTER = 0.45

local remotes = nil
local gestartet = false

type JobInfo = {
	name: string, -- Anzeigename, z. B. "Bauch-Kurier"
	bei: string, -- "als Bauch-Kurier", "in der Kisten-Schicht" (für "Du hast noch einen Job ...")
	wechsel: string, -- "zum Bauch-Kurier", "zur Kisten-Schicht" (für "... um ... zu wechseln")
	abbrechen: (Player) -> (),
}

local arten: { [string]: JobInfo } = {}
local aktiveJobs: { [Player]: string } = {}
-- Laufende Countdowns: Nummer der Uhr je Spieler (eine alte task.delay erkennt sich an einer anderen Nummer)
local uhren: { [Player]: number } = {}
local uhrZahl = 0
-- Letzte Warnung je Spieler: zu welchem Job wollte er wechseln und wann
local warnungen: { [Player]: { art: string, zeit: number } } = {}
-- Wann hat der Spieler zuletzt etwas in seinem Job getan (os.clock)? Für die Teamkasse (Gruppe.luau)
local zuletztAktiv: { [Player]: number } = {}
-- Welcher Job lief zuletzt (bleibt nach dem Ende stehen; der Kurier endet nach jedem Paket)
local letzteArten: { [Player]: string } = {}
-- Wer möchte erfahren, wenn jemand einen Job beginnt? (Gruppe.luau: "Mitmachen"-Hinweis)
local beginnHaken: { (Player, string) -> () } = {}
-- Klänge, die keine Job-Aktion sind: Fehler, Ende der Runde, Bezahlen (sonst hielte der Anteil aus der
-- Teamkasse ein untätiges Gruppenmitglied für immer "aktiv")
local KEINE_AKTION = { Nein = true, ZeitUm = true, Abgeliefert = true, Bonus = true }

-- Abschnitt: Start -------------------------------------------------------------------------------

-- Merkt sich die Remotes. Jeder Job ruft das in seinem init auf, mehrfach ist kein Problem.
function Jobs.init(r)
	if type(r) == "table" then
		remotes = r
	end
	if gestartet then
		return
	end
	gestartet = true
	Players.PlayerRemoving:Connect(function(player)
		aktiveJobs[player] = nil
		warnungen[player] = nil
		uhren[player] = nil
		zuletztAktiv[player] = nil
		letzteArten[player] = nil
	end)
end

-- Abschnitt: Kleine Helfer -----------------------------------------------------------------------

-- Kurze Meldung auf dem Bildschirm des Spielers
function Jobs.meldung(player: Player, text: string)
	if remotes and remotes.Meldung then
		remotes.Meldung:FireClient(player, text)
	end
end

-- Hinweis-Text oben in der Mitte (nil = ausblenden)
function Jobs.hinweis(player: Player, text: string?)
	player:SetAttribute("JobHinweis", text)
end

-- Klang-Signal an den Client (Remote "Klang"), der spielt dazu einen passenden Ton.
-- Namen: JobStart, Schlupp, Pflueck, KisteAuf, KisteAb, Plopp, Abgeliefert, Bonus, Nein,
-- ZeitungWurf, ZeitungLand, ZeitungRein, ZeitungVoll, ZeitungAuf, StammAuf, StammPlumps, StammAb, AxtAuf,
-- ErzPlopp, ErzKling, ErzRein, HackeAuf, ZeitUm, AngelWurf, AngelBiss, FischRein.
-- wert (Zahl, darf fehlen): z. B. Beeren im Bauch, abgeladene Kisten oder bezahlte Perlen.
function Jobs.klang(player: Player, name: string, wert: number?)
	-- Jeder Job meldet seine Aktionen mit einem Klang: daran sieht die Teamkasse, wer gerade mitmacht
	if not KEINE_AKTION[name] then
		zuletztAktiv[player] = os.clock()
	end
	local r = remotes and remotes.Klang
	if not r then
		return -- Remote fehlt (z. B. in einem Test): dann eben ohne Ton
	end
	pcall(function()
		if wert ~= nil then
			r:FireClient(player, name, wert)
		else
			r:FireClient(player, name)
		end
	end)
end

-- Ziel für die Anzeige setzen. Alles, was fehlt, wird gelöscht.
--   pos    = Vector3 der Zielmarke
--   nr     = Hausnummer (nur Kurier)
--   name   = Text auf der Zielmarke
--   symbol = Emoji in der Zielmarke
function Jobs.zielSetzen(player: Player, ziel: { pos: Vector3?, nr: number?, name: string?, symbol: string? })
	player:SetAttribute("JobZiel", ziel.nr)
	player:SetAttribute("JobZielName", ziel.name)
	player:SetAttribute("JobSymbol", ziel.symbol)
	player:SetAttribute("JobZielPos", ziel.pos)
end

-- Ziel-Anzeige ganz weg
function Jobs.zielLoeschen(player: Player)
	player:SetAttribute("JobZiel", nil)
	player:SetAttribute("JobZielPos", nil)
	player:SetAttribute("JobZielName", nil)
	player:SetAttribute("JobSymbol", nil)
end

-- Hinweis und Ziel löschen (am Ende jedes Jobs)
function Jobs.anzeigeLoeschen(player: Player)
	Jobs.hinweis(player, nil)
	Jobs.zielLoeschen(player)
end

-- Schnellstes ehrliches Lauftempo in Studs/s: Grundtempo, alle Tempo-Stufen, Turbo und Booster, dazu
-- 20 % Luft (etwa 45). Schneller kann niemand liefern; wer es doch tut, hat seine Figur versetzt.
-- Zu Fuß. Wer ein Auto besitzt, darf schneller sein: siehe Jobs.tempoFuer.
function Jobs.hoechstesTempo(): number
	local tempo = Config.Basis.Tempo
	for _, f in Config.Faehigkeiten do
		if f.id == "Tempo" then
			tempo += f.maxStufe * f.proStufe
		end
	end
	local robux = (Config :: any).Robux
	if type(robux) == "table" then
		tempo += (tonumber(robux.TurboBonus) or 0) + (tonumber(robux.BoosterBonus) or 0)
	end
	return tempo * 1.2
end
Jobs.MAX_TEMPO = Jobs.hoechstesTempo()

-- Kleidung einer Kategorie (Kleiderschrank) aus- oder wieder einblenden, z. B. Hüte unter dem Grubenhelm
function Jobs.kleidungZeigen(character: Model?, kat: string, zeigen: boolean)
	local koerper = character and character:FindFirstChild("GlibbKoerper")
	if not koerper then
		return
	end
	for _, teil in koerper:GetChildren() do
		if teil:IsA("BasePart") and teil:GetAttribute("Kleidung") == kat then
			local basis = teil:GetAttribute("KleidBasis")
			if typeof(basis) ~= "number" then
				basis = teil.Transparency
				teil:SetAttribute("KleidBasis", basis)
			end
			teil.Transparency = if zeigen then basis :: number else 1
		end
	end
end

-- Mit dem schnellsten Auto (Shared/Fahrzeugtypen.luau, 74 -> etwa 89), ebenfalls mit 20 % Luft
local okF, Fahrzeugtypen = pcall(require, ReplicatedStorage.Shared.Fahrzeugtypen)
Jobs.MAX_TEMPO_AUTO = if okF
		and type(Fahrzeugtypen) == "table"
		and type(Fahrzeugtypen.hoechstesTempo) == "function"
	then math.max(Jobs.MAX_TEMPO, Fahrzeugtypen.hoechstesTempo() * 1.2)
	else Jobs.MAX_TEMPO

-- Höchsttempo für diesen Spieler: zu Fuß, oder mit Auto, sobald er eins besitzt (Attribut "Autos")
function Jobs.tempoFuer(player: Player): number
	local autos = player:GetAttribute("Autos")
	if type(autos) == "string" and autos ~= "" then
		return Jobs.MAX_TEMPO_AUTO
	end
	return Jobs.MAX_TEMPO
end

-- Bauch- und Brust-Hülle der Glibb-Figur durchsichtiger machen (offen = true) oder zurückstellen.
-- Die ursprüngliche Durchsichtigkeit merkt sich das Teil im Attribut BasisTransparenz.
function Jobs.bauchFenster(character: Model?, offen: boolean)
	local koerper = character and character:FindFirstChild("GlibbKoerper")
	if not koerper then
		return
	end
	-- Hüllen und darüber getragene Oberteile (Kleiderschrank), sonst sieht man das Paket nicht
	local teile = {}
	for _, kind in koerper:GetChildren() do
		local kat = kind:GetAttribute("Kleidung")
		if kind.Name == "Bauch" or kind.Name == "Brust" or kat == "Oberteil" or kat == "Hals" then
			table.insert(teile, kind)
		end
	end
	for _, teil in teile do
		if teil:IsA("BasePart") then
			local basis = teil:GetAttribute("BasisTransparenz")
			if typeof(basis) ~= "number" then
				basis = teil.Transparency
				teil:SetAttribute("BasisTransparenz", basis)
			end
			teil.Transparency = if offen then math.max(basis :: number, BAUCH_FENSTER) else basis :: number
		end
	end
end

-- Prompt nur für den Besitzer: Hud.luau blendet Prompts mit fremdem Besitzer aus.
-- extraTag: zusätzlicher Tag (der Kurier nutzt weiter "PaketPrompt")
function Jobs.besitzerPrompt(prompt: ProximityPrompt, player: Player, extraTag: string?)
	prompt:SetAttribute("Besitzer", player.UserId)
	pcall(function()
		CollectionService:AddTag(prompt, Jobs.TAG_BESITZER_PROMPT)
		if extraTag then
			CollectionService:AddTag(prompt, extraTag)
		end
	end)
end

-- Prompt, den der Client nur zeigt, solange der Job läuft (nurBei) oder solange er nicht läuft
-- (nichtBei; mehrere Jobs mit Komma: "Zeitung,Liefer"). Der Server prüft trotzdem selbst, ob die
-- Aktion erlaubt ist.
function Jobs.jobPrompt(prompt: ProximityPrompt, nurBei: string?, nichtBei: string?)
	prompt:SetAttribute("NurBeiJob", nurBei)
	prompt:SetAttribute("NichtBeiJob", nichtBei)
	pcall(function()
		CollectionService:AddTag(prompt, Jobs.TAG_JOB_PROMPT)
	end)
end

-- Steht die Figur nah genug an einem Punkt? (Schutz gegen Tricks: der Prompt allein reicht nicht)
function Jobs.nahGenug(player: Player, pos: Vector3, maxAbstand: number): boolean
	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	if not wurzel or not wurzel:IsA("BasePart") then
		return false
	end
	return (wurzel.Position - pos).Magnitude <= maxAbstand
end

-- Lebt die Figur des Spielers?
function Jobs.lebt(player: Player): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

-- Abschnitt: Ein Job pro Spieler -----------------------------------------------------------------

-- Meldet einen Job an. info: { name = "Bauch-Kurier", bei = "als Bauch-Kurier",
-- wechsel = "zum Bauch-Kurier", abbrechen = function(player) ... end }
function Jobs.registrieren(art: string, info: { [string]: any })
	local name = if type(info.name) == "string" then info.name else art
	arten[art] = {
		name = name,
		bei = if type(info.bei) == "string" then info.bei else "als " .. name,
		wechsel = if type(info.wechsel) == "string" then info.wechsel else "zu " .. name,
		abbrechen = if type(info.abbrechen) == "function" then info.abbrechen else function(_player: Player) end,
	}
end

-- Welcher Job läuft gerade? (nil = keiner)
function Jobs.aktiv(player: Player): string?
	return aktiveJobs[player]
end

-- Will einen Job beginnen. true = los geht's (JobArt ist gesetzt).
-- Läuft ein anderer Job, gibt es beim ersten Versuch nur eine Warnung (false). Ein zweiter Versuch
-- innerhalb von WECHSEL_ZEIT Sekunden bricht den alten Job ab und gibt true zurück.
function Jobs.beginnen(player: Player, art: string): boolean
	local alt = aktiveJobs[player]
	if alt ~= nil and alt ~= art then
		local altInfo = arten[alt]
		local neuInfo = arten[art]
		local w = warnungen[player]
		local jetzt = os.clock()
		if not (w and w.art == art and jetzt - w.zeit <= WECHSEL_ZEIT) then
			-- Erster Versuch: nur warnen
			warnungen[player] = { art = art, zeit = jetzt }
			Jobs.meldung(
				player,
				string.format(
					"Du hast noch einen Job %s. Drück nochmal, um %s zu wechseln.",
					if altInfo then altInfo.bei else "",
					if neuInfo then neuInfo.wechsel else "zum neuen Job"
				)
			)
			Jobs.klang(player, "Nein")
			return false
		end
		-- Zweiter Versuch: alten Job abbrechen (ein Fehler darin hält den Wechsel nicht auf)
		warnungen[player] = nil
		if altInfo then
			local ok, fehler = pcall(altInfo.abbrechen, player)
			if not ok then
				warn("[Jobs] Abbrechen von " .. alt .. " fehlgeschlagen: " .. tostring(fehler))
			end
			Jobs.meldung(player, "Dein Job " .. altInfo.bei .. " ist beendet.")
		end
		Jobs.anzeigeLoeschen(player)
	end
	warnungen[player] = nil
	local neu = aktiveJobs[player] ~= art
	aktiveJobs[player] = art
	player:SetAttribute("JobArt", art)
	zuletztAktiv[player] = os.clock()
	letzteArten[player] = art
	if neu then
		for _, haken in beginnHaken do
			task.spawn(function()
				local ok, fehler = pcall(haken, player, art)
				if not ok then
					warn("[Jobs] Haken beim Jobbeginn fehlgeschlagen: " .. tostring(fehler))
				end
			end)
		end
	end
	return true
end

-- Ruft fn(player, art) auf, sobald jemand einen (anderen) Job beginnt
function Jobs.beimBeginnen(fn: (Player, string) -> ())
	table.insert(beginnHaken, fn)
end

-- Sekunden seit der letzten Aktion im Job (Klang, Jobbeginn); math.huge, wenn noch nie
function Jobs.seitAktion(player: Player): number
	local t = zuletztAktiv[player]
	return if t then os.clock() - t else math.huge
end

-- Der zuletzt begonnene Job (auch wenn er schon zu Ende ist), nil = noch keiner
function Jobs.letzteArt(player: Player): string?
	return letzteArten[player]
end

-- Als aktiv vermerken, ohne Klang (z. B. beim Mithelfen in der Gruppe)
function Jobs.aktion(player: Player)
	zuletztAktiv[player] = os.clock()
end

-- Job ist zu Ende (geschafft, abgebrochen, Figur weg). Ändert nichts, wenn inzwischen ein anderer läuft.
function Jobs.beenden(player: Player, art: string)
	if aktiveJobs[player] == art then
		aktiveJobs[player] = nil
		player:SetAttribute("JobArt", nil)
		Jobs.uhrStoppen(player)
	end
end

-- Abschnitt: Countdown (Runden mit fester Dauer: Holzfäller, Bergwerk) -------------------------------

-- Startet die Uhr: nach sekunden ruft sie beiEnde(player) auf, wenn dann noch derselbe Job (art) läuft
-- und die Uhr nicht inzwischen gestoppt oder neu gestartet wurde. Setzt das Spieler-Attribut JobEnde.
function Jobs.uhrStarten(player: Player, art: string, sekunden: number, beiEnde: (Player) -> ())
	uhrZahl += 1
	local nr = uhrZahl
	uhren[player] = nr
	player:SetAttribute("JobEnde", Workspace:GetServerTimeNow() + sekunden)
	task.delay(sekunden, function()
		if uhren[player] ~= nr then
			return
		end
		uhren[player] = nil
		player:SetAttribute("JobEnde", nil)
		if aktiveJobs[player] ~= art or not player.Parent then
			return
		end
		local ok, fehler = pcall(beiEnde, player)
		if not ok then
			warn("[Jobs] Ende der Runde (" .. art .. ") fehlgeschlagen: " .. tostring(fehler))
		end
	end)
end

-- Uhr anhalten und ausblenden (Job abgebrochen oder beendet)
function Jobs.uhrStoppen(player: Player)
	uhren[player] = nil
	if player:GetAttribute("JobEnde") ~= nil then
		player:SetAttribute("JobEnde", nil)
	end
end

-- Sekunden bis zum Ende der Runde (nil = keine Uhr läuft)
function Jobs.restzeit(player: Player): number?
	local ende = player:GetAttribute("JobEnde")
	if uhren[player] == nil or type(ende) ~= "number" then
		return nil
	end
	return math.max(0, ende - Workspace:GetServerTimeNow())
end

return Jobs
