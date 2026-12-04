-- Kleiderschrank: Kleidung, Gelee-Sorten (Körperfarben) und Gesichter mit Perlen kaufen und anziehen.
--
-- Der Client (KleiderschrankUi.luau) schickt über das Remote "Kleiderschrank" nur Wünsche:
--   { aktion = "zeigen" }                                   aktuellen Stand schicken
--   { aktion = "kaufen", art = "Kleid"|"Sorte"|"Gesicht", nr = Zahl }
--   { aktion = "anziehen", art = ..., nr = Zahl }           (Kleid: nr 0 zusammen mit kat = ausziehen)
--   { aktion = "ausziehen", kat = "Kopf"|... }
-- Alles wird hier geprüft (Typen, Katalog, Perlen, Besitz, Rate-Limit). Der Server antwortet mit
-- FireClient(player, stand): { kleid = {nr...}, sorte = {nr...}, gesicht = {nr...}, traegt = {Kat = nr},
-- traegtSorte = nr, traegtGesicht = nr, perlen = Zahl }.
--
-- Gespeichert wird im Fortschritt des Spielstands (Zahlen, siehe Shared/Kleidung.luau).
-- Während eines Jobs oder beim Umplumpsen wird nicht umgezogen: das Neu-Einkleiden baut die Gelee-Figur
-- neu, und Job-Teile (Paket im Bauch, Helm) hängen an der alten.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Kleidung = require(ReplicatedStorage.Shared.Kleidung)
local PlayerData = require(script.Parent.PlayerData)

local Kleiderschrank = {}

local RATE_LIMIT = 0.25 -- Sekunden zwischen zwei Aktionen eines Spielers

local remote: RemoteEvent? = nil
local remotes: { [string]: RemoteEvent } = {}
local GlibbModul = nil
local letzte: { [Player]: number } = {}

local function meldung(player: Player, text: string)
	local r = remotes.Meldung
	if r then
		r:FireClient(player, text)
	end
end

local function klang(player: Player, name: string)
	local r = remotes.Klang
	if r then
		pcall(function()
			r:FireClient(player, name)
		end)
	end
end

local function hole(player: Player): (string) -> number
	return function(name: string): number
		return PlayerData.getFortschritt(player, name)
	end
end

-- Farbe, Kleidung und Gesicht des Spielers (für Glibb.luau beim Spawnen)
function Kleiderschrank.aussehen(player: Player): Kleidung.Aussehen?
	if not PlayerData.get(player) then
		return nil
	end
	return Kleidung.ausFortschritt(hole(player))
end

local function stand(player: Player)
	local h = hole(player)
	local s = {
		kleid = {},
		sorte = { 1, Kleidung.AVATAR_SORTE },
		gesicht = { 1 },
		traegt = {},
		perlen = PlayerData.getPerlen(player),
	}
	for _, st in Kleidung.STUECKE do
		if h("Kleid" .. st.nr) >= 1 then
			table.insert(s.kleid, st.nr)
		end
	end
	for _, so in Kleidung.SORTEN do
		if so.preis > 0 and h("Sorte" .. so.nr) >= 1 then
			table.insert(s.sorte, so.nr)
		end
	end
	for _, g in Kleidung.GESICHTER do
		if g.nr ~= 1 and h("Gesicht" .. g.nr) >= 1 then
			table.insert(s.gesicht, g.nr)
		end
	end
	local a = Kleidung.ausFortschritt(h)
	for _, nr in a.kleidung do
		local st = Kleidung.stueck(nr)
		if st then
			s.traegt[st.kat] = nr
		end
	end
	-- 0 = nie gewählt: dann trägt der Glibb die Farbe des eigenen Avatars
	s.traegtSorte = if h("TraegtSorte") == 0 then Kleidung.AVATAR_SORTE else h("TraegtSorte")
	s.traegtGesicht = math.max(1, h("TraegtGesicht"))
	return s
end

local function schicke(player: Player)
	if remote then
		remote:FireClient(player, stand(player))
	end
end

-- Darf die Figur gerade neu gebaut werden?
local function darfUmziehen(player: Player): boolean
	if player:GetAttribute("JobArt") then
		meldung(player, "Umziehen geht erst nach dem Job.")
		return false
	end
	local c = player.Character
	if c and c:GetAttribute("Ragdoll") == true then
		meldung(player, "Erst wieder aufstehen, dann umziehen.")
		return false
	end
	return true
end

local function einkleiden(player: Player)
	if GlibbModul and type(GlibbModul.neuEinkleiden) == "function" then
		GlibbModul.neuEinkleiden(player)
	end
end

-- Preis und Speicher-Name eines Artikels (nil = gibt es nicht)
local function artikel(art: string, nr: number): (number?, string?, string?)
	if art == "Kleid" then
		local s = Kleidung.stueck(nr)
		if s then
			return s.preis, "Kleid" .. nr, s.name
		end
	elseif art == "Sorte" then
		local s = Kleidung.sorte(nr)
		if s then
			return s.preis, "Sorte" .. nr, s.name
		end
	elseif art == "Gesicht" then
		local g = Kleidung.gesicht(nr)
		if g then
			return g.preis, "Gesicht" .. nr, g.name
		end
	end
	return nil, nil, nil
end

local function besitzt(player: Player, art: string, nr: number): boolean
	if (art == "Sorte" or art == "Gesicht") and nr == 1 then
		return true
	end
	if art == "Sorte" and nr == Kleidung.AVATAR_SORTE then
		return true
	end
	local _, schluessel = artikel(art, nr)
	return schluessel ~= nil and PlayerData.getFortschritt(player, schluessel :: string) >= 1
end

local function anziehen(player: Player, art: string, nr: number): boolean
	if not besitzt(player, art, nr) then
		return false
	end
	if art == "Kleid" then
		local s = Kleidung.stueck(nr)
		if not s then
			return false
		end
		PlayerData.setFortschritt(player, "Traegt" .. s.kat, nr)
	elseif art == "Sorte" then
		PlayerData.setFortschritt(player, "TraegtSorte", nr)
	elseif art == "Gesicht" then
		PlayerData.setFortschritt(player, "TraegtGesicht", nr)
	else
		return false
	end
	return true
end

local function kaufen(player: Player, art: string, nr: number)
	local preis, schluessel, name = artikel(art, nr)
	if not preis or not schluessel then
		return
	end
	if besitzt(player, art, nr) then
		meldung(player, (name :: string) .. " hast du schon.")
		return
	end
	if not PlayerData.ausgeben(player, preis) then
		meldung(player, "Dafür fehlen dir noch Perlen.")
		klang(player, "Nein")
		return
	end
	PlayerData.setFortschritt(player, schluessel, 1)
	meldung(player, (name :: string) .. " gekauft!")
	klang(player, "Gekauft")
	-- gleich anziehen, wenn das gerade geht (sonst bleibt es im Schrank)
	if not player:GetAttribute("JobArt") then
		anziehen(player, art, nr)
		einkleiden(player)
	end
end

local function aktion(player: Player, wunsch: any)
	if type(wunsch) ~= "table" then
		return
	end
	local jetzt = os.clock()
	if letzte[player] and jetzt - letzte[player] < RATE_LIMIT then
		return
	end
	letzte[player] = jetzt
	if not PlayerData.get(player) then
		meldung(player, "Dein Spielstand lädt noch.")
		return
	end

	local was = wunsch.aktion
	local art = wunsch.art
	local nr = wunsch.nr
	if was == "zeigen" then
		schicke(player)
		return
	end
	if was == "ausziehen" then
		local kat = wunsch.kat
		if type(kat) ~= "string" or not table.find(Kleidung.KATEGORIEN, kat) then
			return
		end
		if not darfUmziehen(player) then
			return
		end
		PlayerData.setFortschritt(player, "Traegt" .. kat, 0)
		einkleiden(player)
		schicke(player)
		return
	end
	if type(art) ~= "string" or type(nr) ~= "number" or nr ~= nr or nr ~= math.floor(nr) then
		return
	end
	if was == "kaufen" then
		kaufen(player, art, nr)
	elseif was == "anziehen" then
		if darfUmziehen(player) and anziehen(player, art, nr) then
			einkleiden(player)
		end
	end
	schicke(player)
end

-- Lobby: dort wird nichts gekauft (der Spielstand wird nur gelesen), aber jeder trägt seine Sachen
function Kleiderschrank.nurAnzeigen(glibb)
	GlibbModul = glibb
	if glibb and type(glibb.setzeAussehenQuelle) == "function" then
		glibb.setzeAussehenQuelle(Kleiderschrank.aussehen)
	end
	PlayerData.beimLaden(function(player)
		local a = Kleiderschrank.aussehen(player)
		if a and (#a.kleidung > 0 or a.farbe or a.gesicht) then
			einkleiden(player)
		end
	end)
end

function Kleiderschrank.init(r: { [string]: RemoteEvent }, glibb)
	remotes = r
	GlibbModul = glibb
	remote = r.Kleiderschrank
	if not remote then
		warn("[Kleiderschrank] Remote fehlt")
		return
	end
	if glibb and type(glibb.setzeAussehenQuelle) == "function" then
		glibb.setzeAussehenQuelle(Kleiderschrank.aussehen)
	end
	remote.OnServerEvent:Connect(function(player, wunsch)
		local ok, fehler = pcall(aktion, player, wunsch)
		if not ok then
			warn("[Kleiderschrank] " .. tostring(fehler))
		end
	end)
	-- Spielstand geladen: Figur mit den gespeicherten Sachen neu einkleiden
	PlayerData.beimLaden(function(player)
		local a = Kleiderschrank.aussehen(player)
		if a and (#a.kleidung > 0 or a.farbe or a.gesicht) and not player:GetAttribute("JobArt") then
			einkleiden(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		letzte[player] = nil
	end)
end

return Kleiderschrank
