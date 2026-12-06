-- Gruppen: Freunde auf dem Server einladen und Jobs zusammen machen (Client: GruppeUi.luau)
--
-- 1. Einladen: Im Gruppen-Fenster (Knopf 🤝) tippt man bei einem anderen Spieler auf "Einladen". Der bekommt
--    eine Karte mit "Annehmen" / "Nein". Eine Gruppe hat höchstens Config.Gruppe.MaxGroesse Glibbs.
--    "Freunde" heißt hier: alle Spieler auf diesem Server, nicht nur die Roblox-Freundesliste.
-- 2. Teamkasse (Gruppe.lohn): Macht jemand aus der Gruppe denselben Job und hat darin gerade etwas getan
--    (Jobs.seitAktion), wird jede Auszahlung mit Teambonus geteilt. Pro Kopf ist das so viel wie allein plus
--    Config.Gruppe.TeamBonus, also kein großer Vorteil, aber ein kleiner Bonus fürs Zusammenspielen.
-- 3. Mitmachen: Beginnt jemand einen Job, bekommen die anderen der Gruppe eine Karte mit "Hinführen".
-- 4. Mithelfen: Gruppenmitglieder dürfen am markierten Baum / an der markierten Erzader des anderen mithacken
--    (HolzJob, BergbauJob) und beim Gelee-Lieferjob als Beifahrer Kisten ausladen und abgeben (LieferJob).
--    Dafür tragen deren Prompts das Attribut GruppeDarf (Hud.luau zeigt sie dann auch Gruppenmitgliedern).
--
-- Spieler-Attribut GruppeId (Zahl, nil = keine Gruppe): Alle mit derselben Zahl sind eine Gruppe.
-- Remote "Gruppe":
--   Client -> Server: ("Einladen", userId), ("Annehmen", userId), ("Ablehnen", userId), ("Verlassen")
--   Server -> Client: ("Einladung", userId, name), ("Mitmachen", userId, name, art)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)

local Gruppe = {}

local ATTRIBUT = "GruppeId"

local gruppen: { [number]: { Player } } = {}
local naechsteId = 0
-- Offene Einladungen: einladungen[eingeladener][einlader] = os.clock()
local einladungen: { [Player]: { [Player]: number } } = {}
local letzteEinladung: { [Player]: number } = {}
local remote: RemoteEvent? = nil

local function cfg(name: string, standard: number): number
	local g = (Config :: any).Gruppe
	local w = if type(g) == "table" then g[name] else nil
	return if type(w) == "number" and w == w then w else standard
end

local function name(player: Player): string
	local n = player.DisplayName
	return if type(n) == "string" and n ~= "" then n else player.Name
end

local function senden(player: Player, ...: any)
	local r = remote
	if r and player.Parent then
		local args = table.pack(...)
		pcall(function()
			r:FireClient(player, table.unpack(args, 1, args.n))
		end)
	end
end

local function idVon(player: Player): number?
	local id = player:GetAttribute(ATTRIBUT)
	return if type(id) == "number" and gruppen[id] then id else nil
end

-- Alle in der Gruppe des Spielers (er selbst zuerst). Ohne Gruppe nur er selbst.
function Gruppe.mitglieder(player: Player): { Player }
	local id = idVon(player)
	local liste = { player }
	if id then
		for _, p in gruppen[id] do
			if p ~= player and p.Parent then
				table.insert(liste, p)
			end
		end
	end
	return liste
end

-- Sind zwei Spieler in derselben Gruppe?
function Gruppe.zusammen(a: Player?, b: Player?): boolean
	if not a or not b or a == b then
		return false
	end
	local id = idVon(a)
	return id ~= nil and id == idVon(b)
end

-- Abschnitt: Teamkasse ---------------------------------------------------------------------------

-- Bezahlt eine Job-Auszahlung. Allein: alles an player (wie PlayerData.addPerlen). In der Gruppe: Alle, die
-- denselben Job (art) gerade mitmachen, und alle helfer bekommen gleiche Teile von betrag plus Teambonus.
-- Liefert den eigenen Anteil.
function Gruppe.lohn(player: Player, art: string, betrag: number, helfer: { Player }?): number
	betrag = math.max(0, math.floor(betrag))
	local teilnehmer = { player }
	local drin: { [Player]: boolean } = { [player] = true }
	local fenster = cfg("AktivFenster", 90)
	for _, p in Gruppe.mitglieder(player) do
		-- Macht denselben Job, oder hat ihn gerade beendet und noch keinen anderen (Kurier: ein Paket = ein Job)
		local aktiv = Jobs.aktiv(p)
		local gleich = aktiv == art or (aktiv == nil and Jobs.letzteArt(p) == art)
		if not drin[p] and gleich and Jobs.seitAktion(p) <= fenster then
			drin[p] = true
			table.insert(teilnehmer, p)
		end
	end
	for _, p in helfer or {} do
		if not drin[p] and p.Parent and Gruppe.zusammen(player, p) then
			drin[p] = true
			table.insert(teilnehmer, p)
		end
	end
	if #teilnehmer == 1 or betrag == 0 then
		PlayerData.addPerlen(player, betrag)
		return betrag
	end
	local summe = math.floor(betrag * (1 + math.max(0, cfg("TeamBonus", 0.1))) + 0.5)
	local anteil = math.floor(summe / #teilnehmer)
	local eigen = summe - anteil * (#teilnehmer - 1) -- der Rest vom Teilen geht an den, der es verdient hat
	PlayerData.addPerlen(player, eigen)
	-- Etwas später, sonst überschreibt die Meldung des Jobs ("Geliefert! +30 Perlen") diese gleich wieder
	local text = string.format("🤝 Teamkasse: %d Perlen durch %d, Du bekommst +%d", summe, #teilnehmer, eigen)
	task.delay(1.5, function()
		if player.Parent then
			Jobs.meldung(player, text)
		end
	end)
	for i = 2, #teilnehmer do
		local p = teilnehmer[i]
		PlayerData.addPerlen(p, anteil)
		Jobs.meldung(p, string.format("🤝 Teamkasse von %s: +%d Perlen", name(player), anteil))
		Jobs.klang(p, "Abgeliefert", anteil)
	end
	return eigen
end

-- Abschnitt: Gruppen bilden und verlassen --------------------------------------------------------

local function attributSetzen(player: Player, id: number?)
	if player.Parent then
		player:SetAttribute(ATTRIBUT, id)
	end
end

local function verlassen(player: Player, still: boolean?)
	local id = idVon(player)
	attributSetzen(player, nil)
	if not id then
		return
	end
	local liste = gruppen[id]
	local i = table.find(liste, player)
	if i then
		table.remove(liste, i)
	end
	if not still then
		Jobs.meldung(player, "Du hast die Gruppe verlassen.")
	end
	for _, p in liste do
		Jobs.meldung(p, name(player) .. " hat die Gruppe verlassen.")
	end
	if #liste <= 1 then
		-- Allein ist keine Gruppe mehr
		for _, p in liste do
			attributSetzen(p, nil)
		end
		gruppen[id] = nil
	end
end

local function einladen(von: Player, userId: any)
	if type(userId) ~= "number" then
		return
	end
	local ziel = Players:GetPlayerByUserId(userId)
	if not ziel or ziel == von then
		return
	end
	local jetzt = os.clock()
	if jetzt - (letzteEinladung[von] or -math.huge) < cfg("EinladenPause", 3) then
		return
	end
	letzteEinladung[von] = jetzt
	if Gruppe.zusammen(von, ziel) then
		Jobs.meldung(von, name(ziel) .. " ist schon in Deiner Gruppe.")
		return
	end
	if #Gruppe.mitglieder(von) >= cfg("MaxGroesse", 4) then
		Jobs.meldung(von, "Deine Gruppe ist voll.")
		Jobs.klang(von, "Nein")
		return
	end
	local offen = einladungen[ziel] or {}
	einladungen[ziel] = offen
	offen[von] = jetzt
	senden(ziel, "Einladung", von.UserId, name(von))
	Jobs.meldung(von, "Einladung an " .. name(ziel) .. " geschickt.")
end

local function annehmen(player: Player, userId: any)
	if type(userId) ~= "number" then
		return
	end
	local von = Players:GetPlayerByUserId(userId)
	local offen = einladungen[player]
	local zeit = if offen and von then offen[von] else nil
	if offen and von then
		offen[von] = nil
	end
	if not von or not zeit or os.clock() - zeit > cfg("EinladungGueltig", 40) then
		Jobs.meldung(player, "Die Einladung gilt nicht mehr.")
		return
	end
	if Gruppe.zusammen(von, player) then
		return
	end
	if #Gruppe.mitglieder(von) >= cfg("MaxGroesse", 4) then
		Jobs.meldung(player, "Die Gruppe von " .. name(von) .. " ist schon voll.")
		Jobs.klang(player, "Nein")
		return
	end
	-- Wer schon in einer anderen Gruppe ist, wechselt
	verlassen(player, true)
	local id = idVon(von)
	if not id then
		naechsteId += 1
		id = naechsteId
		gruppen[id] = { von }
		attributSetzen(von, id)
	end
	local liste = gruppen[id :: number]
	for _, p in liste do
		Jobs.meldung(p, "🤝 " .. name(player) .. " ist jetzt in Deiner Gruppe!")
		Jobs.klang(p, "Plopp")
	end
	table.insert(liste, player)
	attributSetzen(player, id)
	Jobs.meldung(
		player,
		"🤝 Du bist in der Gruppe von " .. name(von) .. "! Im selben Job teilt Ihr den Lohn, mit Teambonus."
	)
	Jobs.klang(player, "Bonus")
end

local function ablehnen(player: Player, userId: any)
	if type(userId) ~= "number" then
		return
	end
	local von = Players:GetPlayerByUserId(userId)
	local offen = einladungen[player]
	if offen and von and offen[von] then
		offen[von] = nil
		Jobs.meldung(von, name(player) .. " möchte gerade nicht in die Gruppe.")
	end
end

-- Abschnitt: Mitmachen-Hinweis -------------------------------------------------------------------

local gemeldet: { [Player]: { art: string, zeit: number } } = {}
local MELDE_PAUSE = 120 -- Sekunden: derselbe Job wird so lange nicht nochmal gemeldet (Kurier: jedes Paket ein Job)

local function jobBegonnen(player: Player, art: string)
	local alt = gemeldet[player]
	local jetzt = os.clock()
	if alt and alt.art == art and jetzt - alt.zeit < MELDE_PAUSE then
		return
	end
	gemeldet[player] = { art = art, zeit = jetzt }
	for _, p in Gruppe.mitglieder(player) do
		if p ~= player and Jobs.aktiv(p) ~= art then
			senden(p, "Mitmachen", player.UserId, name(player), art)
		end
	end
end

-- Abschnitt: Start -------------------------------------------------------------------------------

function Gruppe.init(remotes)
	remote = remotes and remotes.Gruppe
	Jobs.init(remotes)
	Jobs.beimBeginnen(jobBegonnen)
	local r = remote
	if r then
		r.OnServerEvent:Connect(function(player: Player, aktion: any, wert: any)
			local ok, fehler = pcall(function()
				if aktion == "Einladen" then
					einladen(player, wert)
				elseif aktion == "Annehmen" then
					annehmen(player, wert)
				elseif aktion == "Ablehnen" then
					ablehnen(player, wert)
				elseif aktion == "Verlassen" then
					verlassen(player)
				end
			end)
			if not ok then
				warn("[Gruppe] " .. tostring(fehler))
			end
		end)
	end
	Players.PlayerRemoving:Connect(function(player)
		verlassen(player, true)
		einladungen[player] = nil
		letzteEinladung[player] = nil
		gemeldet[player] = nil
		for _, offen in einladungen do
			offen[player] = nil
		end
	end)
end

-- Nur für Tests (Studio / Simulation)
Gruppe._intern = {
	einladen = einladen,
	annehmen = annehmen,
	ablehnen = ablehnen,
	verlassen = verlassen,
	gruppen = gruppen,
}

return Gruppe
