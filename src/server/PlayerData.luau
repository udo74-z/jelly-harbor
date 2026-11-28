-- Speichert die Perlen (und später Fahrzeuge usw.) jedes Spielers im DataStore.
--
-- Hinweis für Roblox Studio: Damit das Speichern beim Testen klappt, muss unter
-- Spieleinstellungen > Sicherheit "Studio-Zugriff auf API-Dienste aktivieren" an sein.
-- Ohne diese Einstellung läuft das Spiel trotzdem, es wird nur nichts gespeichert.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local PlayerData = {}

local STORE_NAME = "JellyHarbor_Spieler_v1"
local AUTOSPEICHERN_SEKUNDEN = 120

type Daten = {
	Perlen: number,
	Fahrzeuge: { string },
	Version: number,
}

local store: DataStore? = nil
local cache: { [Player]: Daten } = {}
local darfSpeichern: { [Player]: boolean } = {}

local function standardDaten(): Daten
	return {
		Perlen = Config.StartPerlen,
		Fahrzeuge = {},
		Version = 1,
	}
end

local function schluessel(player: Player): string
	return "Spieler_" .. player.UserId
end

local function zeigePerlen(player: Player)
	local d = cache[player]
	if not d then
		return
	end
	player:SetAttribute("Perlen", d.Perlen)
	local stats = player:FindFirstChild("leaderstats")
	local wert = stats and stats:FindFirstChild("Perlen")
	if wert then
		(wert :: IntValue).Value = d.Perlen
	end
end

local function laden(player: Player)
	local daten = standardDaten()
	local geladen = store == nil -- ohne DataStore gibt es nichts zu laden, aber auch nichts zu speichern

	if store then
		local ok, ergebnis
		for versuch = 1, 3 do
			ok, ergebnis = pcall(function()
				return (store :: DataStore):GetAsync(schluessel(player))
			end)
			if ok then
				break
			end
			task.wait(versuch)
		end

		if ok then
			geladen = true
			if type(ergebnis) == "table" then
				for k, v in ergebnis do
					(daten :: any)[k] = v
				end
			end
		else
			warn("[PlayerData] Laden fehlgeschlagen für " .. player.Name .. ": " .. tostring(ergebnis))
		end
	end

	if not player.Parent then
		return -- Spieler ist schon wieder weg
	end

	cache[player] = daten
	-- Nur speichern, wenn das Laden geklappt hat. Sonst würden alte Daten überschrieben.
	darfSpeichern[player] = geladen and store ~= nil

	local stats = Instance.new("Folder")
	stats.Name = "leaderstats"
	local perlen = Instance.new("IntValue")
	perlen.Name = "Perlen"
	perlen.Parent = stats
	stats.Parent = player

	zeigePerlen(player)
end

local function speichern(player: Player)
	local d = cache[player]
	if not store or not d or not darfSpeichern[player] then
		return
	end
	local ok, fehler = pcall(function()
		(store :: DataStore):UpdateAsync(schluessel(player), function()
			return d
		end)
	end)
	if not ok then
		warn("[PlayerData] Speichern fehlgeschlagen für " .. player.Name .. ": " .. tostring(fehler))
	end
end

function PlayerData.getPerlen(player: Player): number
	local d = cache[player]
	return d and d.Perlen or 0
end

function PlayerData.addPerlen(player: Player, anzahl: number)
	local d = cache[player]
	if not d then
		return
	end
	d.Perlen = math.max(0, d.Perlen + math.floor(anzahl))
	zeigePerlen(player)
end

function PlayerData.init()
	local ok, ergebnis = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = ergebnis
	else
		warn("[PlayerData] DataStore nicht verfügbar, es wird nicht gespeichert: " .. tostring(ergebnis))
	end

	Players.PlayerAdded:Connect(laden)
	for _, player in Players:GetPlayers() do
		task.spawn(laden, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		speichern(player)
		cache[player] = nil
		darfSpeichern[player] = nil
	end)

	-- Regelmäßig zwischenspeichern
	task.spawn(function()
		while true do
			task.wait(AUTOSPEICHERN_SEKUNDEN)
			for _, player in Players:GetPlayers() do
				task.spawn(speichern, player)
			end
		end
	end)

	-- Beim Herunterfahren des Servers alle speichern
	game:BindToClose(function()
		local offen = 0
		for _, player in Players:GetPlayers() do
			offen += 1
			task.spawn(function()
				speichern(player)
				offen -= 1
			end)
		end
		local start = os.clock()
		while offen > 0 and os.clock() - start < 25 do
			task.wait(0.1)
		end
	end)
end

return PlayerData
