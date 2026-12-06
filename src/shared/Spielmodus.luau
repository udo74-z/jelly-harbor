-- Spielmodus: Welche Art Server ist das hier?
--
-- Jelly Harbor hat nur einen Roblox-Ort. Was ein Server baut, hängt davon ab, wie er gestartet wurde:
--   "Lobby"  : veröffentlicht, öffentlicher Server            -> nur der Fähranleger "Wackelkai"
--   "Spiel"  : reservierter oder privater Server, oder Lobby aus -> die Welt wie bisher
--   "Studio" : Test in Roblox Studio (Lobby an)                -> Welt UND Lobby, Fahrt wird nachgespielt
--
-- Server: Spielmodus.festlegen() ganz am Anfang von Main.server. Das setzt das Workspace-Attribut
-- "Spielmodus", das die Clients mit Spielmodus.get() lesen.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Config)

export type Modus = "Lobby" | "Spiel" | "Studio"

local Spielmodus = {}

local ATTRIBUT = "Spielmodus"
local CLIENT_WARTEZEIT = 10 -- so lange wartet ein Client höchstens auf das Attribut

local festgelegt: Modus? = nil
local clientWartenBis: number? = nil -- Client: bis dahin wird auf das Attribut gewartet, danach nie wieder
local clientGewarnt = false

local function gueltig(wert: any): boolean
	return wert == "Lobby" or wert == "Spiel" or wert == "Studio"
end

-- Liest ein Feld aus Config.Lobby. Fehlt es (oder hat es den falschen Typ), gilt der Standard.
local function lobbyWert(name: string, standard: boolean): boolean
	local lobby = (Config :: any).Lobby
	if type(lobby) ~= "table" then
		return standard
	end
	local wert = lobby[name]
	if type(wert) ~= "boolean" then
		return standard
	end
	return wert
end

local function istStudio(): boolean
	local ok, ergebnis = pcall(function()
		return RunService:IsStudio()
	end)
	return ok and ergebnis == true
end

-- Rechnet den Modus aus (ohne etwas zu setzen)
local function berechne(): Modus
	if not lobbyWert("Aktiv", true) then
		return "Spiel"
	end
	if istStudio() then
		if lobbyWert("InStudio", true) then
			return "Studio"
		end
		return "Spiel"
	end
	-- Veröffentlicht: reservierte Server (eine Fähren-Gruppe) und private Server sind Spiele,
	-- öffentliche Server sind Lobbys.
	local ok, privatId = pcall(function()
		return game.PrivateServerId
	end)
	if ok and type(privatId) == "string" and privatId ~= "" then
		return "Spiel"
	end
	return "Lobby"
end

-- Nur auf dem Server: legt den Modus einmal fest und gibt ihn zurück.
function Spielmodus.festlegen(): Modus
	if festgelegt then
		return Spielmodus.get() -- schon festgelegt (get beachtet eine Umstellung durch Main.server)
	end
	if RunService:IsClient() then
		-- Auf dem Client gibt es nichts festzulegen, dort wird nur gelesen
		return Spielmodus.get()
	end
	local modus = berechne()
	festgelegt = modus
	Workspace:SetAttribute(ATTRIBUT, modus)
	print("[Spielmodus] " .. modus)
	return modus
end

-- Server: der festgelegte Modus. Client: das Workspace-Attribut (wartet höchstens 10 s, sonst "Spiel").
function Spielmodus.get(): Modus
	if not RunService:IsClient() then
		if not festgelegt then
			return Spielmodus.festlegen()
		end
		-- Main.server darf den Modus im Notfall noch umstellen (z. B. Lobby-Bau gescheitert -> "Spiel").
		-- Dann gilt das Workspace-Attribut, genau wie auf den Clients.
		local wert = Workspace:GetAttribute(ATTRIBUT)
		if gueltig(wert) and wert ~= festgelegt then
			festgelegt = wert :: Modus
		end
		return festgelegt :: Modus
	end

	-- Client: immer das aktuelle Attribut (es kommt mit dem Workspace vom Server)
	local wert = Workspace:GetAttribute(ATTRIBUT)
	if gueltig(wert) then
		return wert :: Modus
	end
	-- Höchstens 10 s ab dem ersten Aufruf warten (auch wenn mehrere Skripte gleichzeitig fragen)
	if not clientWartenBis then
		clientWartenBis = os.clock() + CLIENT_WARTEZEIT
	end
	while not gueltig(wert) and os.clock() < (clientWartenBis :: number) do
		task.wait(0.1)
		wert = Workspace:GetAttribute(ATTRIBUT)
	end
	if gueltig(wert) then
		return wert :: Modus
	end
	if not clientGewarnt then
		clientGewarnt = true
		warn('[Spielmodus] Kein Spielmodus vom Server bekommen, nehme "Spiel"')
	end
	return "Spiel"
end

-- Gibt es hier die Welt (Stadt, Festland ...)?
function Spielmodus.hatWelt(): boolean
	local modus = Spielmodus.get()
	return modus == "Spiel" or modus == "Studio"
end

-- Gibt es hier die Lobby (Wackelkai)?
function Spielmodus.hatLobby(): boolean
	local modus = Spielmodus.get()
	return modus == "Lobby" or modus == "Studio"
end

return Spielmodus
