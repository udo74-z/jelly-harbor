-- Fähigkeiten-Shop "Wabbel-Werkstatt": Upgrades mit Perlen oder Robux, Speed-Booster, Turbo-Glibb.
--
-- Sicherheit:
-- - Der Client schickt nur Wünsche (ShopAktion). Alles wird hier geprüft: Typen, erlaubte Werte,
--   Rate-Limit, Perlen-Stand, Maximalstufe.
-- - Robux-Artikel werden nur nach bestätigtem Kauf gewährt (ProcessReceipt bzw.
--   PromptGamePassPurchaseFinished). Einzige Ausnahme: In Roblox Studio wird ein Artikel mit
--   ID 0 (noch nicht eingerichtet) zum Testen sofort simuliert.
-- - ProcessReceipt ist idempotent: Jede PurchaseId wird gespeichert (PlayerData.Kaeufe) und nur
--   einmal gewährt. Erst wenn der Spielstand sicher gespeichert ist, melden wir PurchaseGranted.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Faehigkeiten = require(script.Parent.Faehigkeiten)
local PlayerData = require(script.Parent.PlayerData)

local Shop = {}

local RATE_LIMIT = 0.3 -- Sekunden zwischen zwei Shop-Aktionen eines Spielers
local DATEN_WARTEN = 10 -- Sekunden, die ProcessReceipt auf geladene Daten wartet

local remotes = nil
local letzteAktion: { [Player]: number } = {}
local produkte: { [number]: (Player) -> string } = {} -- ProductId -> Gewährung (liefert Meldung)
local inArbeit: { [string]: boolean } = {} -- PurchaseIds, die gerade verarbeitet werden

local function meldung(player: Player, text: string)
	if remotes and remotes.Meldung then
		remotes.Meldung:FireClient(player, text)
	end
end

-- Klang-Signal an den Client (Remote "Klang", siehe Klaenge.luau). Fehlt das Remote, bleibt es still.
local function klang(player: Player, name: string)
	local r = remotes and remotes.Klang
	if not r then
		return
	end
	pcall(function()
		r:FireClient(player, name)
	end)
end

-- Kauf geklappt: Meldung und fröhlicher Klang "Gekauft" (genau einmal je Kauf)
local function gekauft(player: Player, text: string)
	meldung(player, text)
	klang(player, "Gekauft")
end

-- Kauf abgelehnt: Meldung und leises "Nein" (genau einmal je Ablehnung)
local function abgelehnt(player: Player, text: string)
	meldung(player, text)
	klang(player, "Nein")
end

local function faehigkeitName(id: string): string
	for _, f in Config.Faehigkeiten do
		if f.id == id then
			return f.name
		end
	end
	return id
end

local function istStudio(): boolean
	local ok, ergebnis = pcall(function()
		return RunService:IsStudio()
	end)
	return ok and ergebnis == true
end

-- Gültige Robux-ID (positive ganze Zahl)? 0 = noch nicht eingerichtet
local function idGesetzt(id: any): boolean
	return type(id) == "number" and id > 0 and id == math.floor(id)
end

-- Abschnitt: Gewährungen (nur nach bestätigtem Kauf oder Studio-Test aufrufen) ----------------

local function gewaehreUpgrade(player: Player, id: string): string
	if Faehigkeiten.erhoehen(player, id) then
		return string.format(
			"%s verbessert! Jetzt Stufe %d von %d.",
			faehigkeitName(id),
			Faehigkeiten.stufe(player, id),
			Faehigkeiten.maxStufe(id)
		)
	end
	-- Inzwischen schon Maximalstufe: Perlen als Ausgleich
	local preise = Config.UpgradePreise
	local wert = preise[Faehigkeiten.maxStufe(id)] or preise[#preise] or 0
	PlayerData.addPerlen(player, wert)
	return string.format(
		"%s ist schon auf Maximalstufe. Du bekommst %d Perlen gutgeschrieben!",
		faehigkeitName(id),
		wert
	)
end

local function gewaehreBooster(player: Player): string
	Faehigkeiten.boosterHinzufuegen(player, Config.Robux.BoosterSekunden)
	local minuten = math.floor(Faehigkeiten.boosterRest(player) / 60 + 0.5)
	return string.format("Speed-Booster aktiv! Noch %d Minuten Wusch-Tempo.", minuten)
end

local function gewaehreTurbo(player: Player): string
	Faehigkeiten.setzeTurbo(player, true)
	return "Turbo-Glibb gehört jetzt dir: dauerhaft schneller!"
end

-- Abschnitt: Robux-Kauf anstoßen --------------------------------------------------------------

-- Studio-Test (ID 0 in Studio), "nicht eingerichtet" (ID 0 live) oder echter Kaufdialog
local function robuxProdukt(player: Player, produktId: any, gewaehren: (Player) -> string)
	if not idGesetzt(produktId) then
		if istStudio() then
			if not PlayerData.get(player) then
				abgelehnt(player, "Einen Moment, deine Daten werden noch geladen.")
				return
			end
			gekauft(player, "(Studio-Test) " .. gewaehren(player))
		else
			abgelehnt(player, "Dieser Artikel ist noch nicht eingerichtet.")
		end
		return
	end
	local ok, fehler = pcall(function()
		MarketplaceService:PromptProductPurchase(player, produktId)
	end)
	if not ok then
		warn("[Shop] Kaufdialog fehlgeschlagen: " .. tostring(fehler))
		abgelehnt(player, "Der Kauf klappt gerade nicht. Versuch es gleich nochmal.")
	end
end

local function turboKaufen(player: Player)
	if Faehigkeiten.hatTurbo(player) then
		abgelehnt(player, "Du hast Turbo-Glibb schon!")
		return
	end
	local passId = Config.Robux.TurboPassId
	if not idGesetzt(passId) then
		if istStudio() then
			gekauft(player, "(Studio-Test) " .. gewaehreTurbo(player))
		else
			abgelehnt(player, "Dieser Artikel ist noch nicht eingerichtet.")
		end
		return
	end
	local ok, fehler = pcall(function()
		MarketplaceService:PromptGamePassPurchase(player, passId)
	end)
	if not ok then
		warn("[Shop] Game-Pass-Dialog fehlgeschlagen: " .. tostring(fehler))
		abgelehnt(player, "Der Kauf klappt gerade nicht. Versuch es gleich nochmal.")
	end
end

-- Abschnitt: Shop-Aktionen vom Client ---------------------------------------------------------

local function upgradeMitPerlen(player: Player, id: string)
	local stufe = Faehigkeiten.stufe(player, id)
	local max = Faehigkeiten.maxStufe(id)
	if stufe >= max then
		abgelehnt(player, faehigkeitName(id) .. " ist schon auf Maximalstufe!")
		return
	end
	local preis = Config.UpgradePreise[stufe + 1]
	if type(preis) ~= "number" then
		return
	end
	if not PlayerData.ausgeben(player, preis) then
		local fehlt = preis - PlayerData.getPerlen(player)
		abgelehnt(player, string.format("Dir fehlen noch %d Perlen für %s.", fehlt, faehigkeitName(id)))
		return
	end
	if Faehigkeiten.erhoehen(player, id) then
		gekauft(player, string.format("%s verbessert! Jetzt Stufe %d von %d.", faehigkeitName(id), stufe + 1, max))
	else
		PlayerData.addPerlen(player, preis) -- sollte nicht passieren: zurückgeben
	end
end

local function upgradeMitRobux(player: Player, id: string)
	if Faehigkeiten.stufe(player, id) >= Faehigkeiten.maxStufe(id) then
		abgelehnt(player, faehigkeitName(id) .. " ist schon auf Maximalstufe!")
		return
	end
	local ids = Config.Robux.UpgradeProduktIds
	robuxProdukt(player, ids and ids[id] or 0, function(p)
		return gewaehreUpgrade(p, id)
	end)
end

local function aktion(player: Player, a: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	-- Rate-Limit
	local t = os.clock()
	if letzteAktion[player] and t - letzteAktion[player] < RATE_LIMIT then
		return
	end
	letzteAktion[player] = t

	if type(a) ~= "table" then
		return
	end
	local art = rawget(a, "art")
	if art == "Upgrade" then
		local id = rawget(a, "faehigkeit")
		local mit = rawget(a, "mit")
		if not Faehigkeiten.gibtEs(id) or (mit ~= "Perlen" and mit ~= "Robux") then
			return
		end
		if not PlayerData.get(player) then
			abgelehnt(player, "Einen Moment, deine Daten werden noch geladen.")
			return
		end
		if mit == "Perlen" then
			upgradeMitPerlen(player, id)
		else
			upgradeMitRobux(player, id)
		end
	elseif art == "Booster" then
		robuxProdukt(player, Config.Robux.BoosterProduktId, gewaehreBooster)
	elseif art == "Turbo" then
		turboKaufen(player)
	end
end

-- Abschnitt: ProcessReceipt ------------------------------------------------------------------

-- Ist der Kauf sicher gespeichert? In Studio ohne DataStore-Zugriff (Testkäufe kosten nichts)
-- gilt er als gespeichert, damit man dort weiter testen kann.
local function sichern(player: Player): boolean
	if PlayerData.speichernJetzt(player) then
		return true
	end
	return istStudio() and not PlayerData.speichernMoeglich(player)
end

local function verarbeite(info: any): Enum.ProductPurchaseDecision
	local NICHT = Enum.ProductPurchaseDecision.NotProcessedYet
	if type(info) ~= "table" then
		return NICHT
	end
	local userId, produktId, kaufId = info.PlayerId, info.ProductId, info.PurchaseId
	if type(userId) ~= "number" or type(produktId) ~= "number" or kaufId == nil then
		return NICHT
	end
	kaufId = tostring(kaufId)

	local gewaehren = produkte[produktId]
	if not gewaehren then
		warn("[Shop] Unbekannte ProductId " .. tostring(produktId) .. " - Kauf bleibt offen.")
		return NICHT
	end

	local player = Players:GetPlayerByUserId(userId)
	if not player then
		return NICHT -- Roblox versucht es beim nächsten Beitritt erneut
	end
	if not PlayerData.warteAufDaten(player, DATEN_WARTEN) then
		return NICHT
	end

	-- Schon gewährt (in dieser oder einer früheren Sitzung)? Nur noch sicher speichern.
	if PlayerData.hatKauf(player, kaufId) then
		return if sichern(player) then Enum.ProductPurchaseDecision.PurchaseGranted else NICHT
	end

	-- Gewähren und merken passieren ohne Pause dazwischen, damit kein Speichern dazwischenfunkt
	local ok, text = pcall(gewaehren, player)
	if not ok then
		warn("[Shop] Gewähren fehlgeschlagen: " .. tostring(text))
		return NICHT
	end
	PlayerData.merkeKauf(player, kaufId)
	gekauft(player, "Danke für deinen Kauf! " .. tostring(text))

	return if sichern(player) then Enum.ProductPurchaseDecision.PurchaseGranted else NICHT
end

local function processReceipt(info: any): Enum.ProductPurchaseDecision
	local kaufId = type(info) == "table" and info.PurchaseId and tostring(info.PurchaseId) or nil
	if kaufId then
		if inArbeit[kaufId] then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		inArbeit[kaufId] = true
	end
	local ok, ergebnis = pcall(verarbeite, info)
	if kaufId then
		inArbeit[kaufId] = nil
	end
	if not ok then
		warn("[Shop] ProcessReceipt-Fehler: " .. tostring(ergebnis))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	return ergebnis
end

-- Abschnitt: Start ---------------------------------------------------------------------------

local function produktEintragen(id: any, gewaehren: (Player) -> string)
	if not idGesetzt(id) then
		return
	end
	if produkte[id] then
		warn("[Shop] ProductId " .. tostring(id) .. " ist doppelt in Config.Robux eingetragen!")
		return
	end
	produkte[id] = gewaehren
end

function Shop.init(welt, r)
	remotes = r

	-- Developer Products
	produktEintragen(Config.Robux.BoosterProduktId, gewaehreBooster)
	for _, f in Config.Faehigkeiten do
		local fid = f.id
		produktEintragen(Config.Robux.UpgradeProduktIds[fid], function(player)
			return gewaehreUpgrade(player, fid)
		end)
	end
	MarketplaceService.ProcessReceipt = processReceipt

	-- Game Pass "Turbo-Glibb"
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, wurdeGekauft)
		if wurdeGekauft ~= true or not idGesetzt(Config.Robux.TurboPassId) or passId ~= Config.Robux.TurboPassId then
			return
		end
		if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
			return
		end
		-- Dem Ereignis glauben, wie es auch die Roblox-Anleitung macht. Nicht noch einmal mit
		-- UserOwnsGamePassAsync nachfragen: Roblox merkt sich dort das alte "nein" und liefert direkt
		-- nach einem Kauf im Spiel oft noch false, dann ginge ein echter Käufer leer aus.
		-- Turbo gilt hier nur für diesen Besuch und wird nicht gespeichert. Beim nächsten Beitritt prüft
		-- Faehigkeiten (pruefeTurboPass) den Besitz neu. Ein vorgetäuschtes Ereignis bringt also höchstens
		-- für einen Besuch mehr Tempo, und das Tempo der eigenen Figur kann ein manipulierter Client
		-- ohnehin selbst verstellen.
		if Faehigkeiten.hatTurbo(player) then
			return
		end
		gekauft(player, "Danke für deinen Kauf! " .. gewaehreTurbo(player))
	end)

	-- Laden-Theke: Shop-Fenster öffnen
	local theke = welt and welt.Ladentheke
	if typeof(theke) == "Instance" and theke:IsA("BasePart") then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "ShopPrompt"
		prompt.ActionText = "Fähigkeiten ansehen"
		prompt.ObjectText = "Wabbel-Werkstatt"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 12
		prompt.RequiresLineOfSight = false
		prompt.Parent = theke
		prompt.Triggered:Connect(function(player)
			remotes.ShopOeffnen:FireClient(player)
		end)
	else
		warn("[Shop] Keine Ladentheke in der Welt gefunden. Der Shop öffnet sich nur über den Knopf.")
	end

	remotes.ShopAktion.OnServerEvent:Connect(aktion)

	Players.PlayerRemoving:Connect(function(player)
		letzteAktion[player] = nil
	end)
end

return Shop
