-- Fahrgeschäfte: Mitfahren im Riesenrad "Glibberrad" und im Glibb-Karussell auf dem Steg der Perlenbucht.
--
-- Die Sitze baut Zonen/Perlenbucht.luau in die drehenden Models (Gondeln, Karussell-Glibbs). Jeder Sitz ist ein echter
-- Roblox-Seat mit dem Tag "Mitfahrsitz", den Attributen
--   Fahrt      (string)   Name für Meldungen, z. B. "Glibberrad"
--   Nah        (Vector3)  Mitte der Anlage (für die Abstands-Prüfung)
--   NahRadius  (number)   so nah muss man an der Mitte stehen
-- und einem ProximityPrompt "Einsteigen" (Karussell: "Aufsteigen") als Kind.
--
-- Wichtig: Der Server bewegt die Anlagen nie (das macht jeder Bildschirm selbst, src/client/Drehteile.luau).
-- Auf dem Server steht ein Sitz darum immer an seiner Bau-Lage. Deshalb prüfen wir beim Einsteigen nur den
-- Abstand zur Mitte der Anlage, nicht zum Sitz. Sitzt die Figur, ist sie an den Sitz geschweißt und fährt auf
-- jedem Bildschirm mit, weil dort der Sitz bewegt wird (wie beim Inselboot).
-- Den Sprung aus großer Höhe verhindert der Bildschirm-Teil (src/client/Mitfahren.luau).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Jobs = require(script.Parent.Jobs)

local Fahrgeschaefte = {}

local TAG = "Mitfahrsitz"
local PAUSE = 0.5 -- Sekunden zwischen zwei Einsteige-Versuchen eines Spielers

local letzterVersuch: { [Player]: number } = {}
local bekannt: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local gestartet = false

local function humanoidVon(player: Player): Humanoid?
	local character = player.Character
	local h = character and character:FindFirstChildOfClass("Humanoid")
	return if h and h.Health > 0 then h else nil
end

local function einsteigen(player: Player, sitz: Seat)
	local jetzt = os.clock()
	if (letzterVersuch[player] or 0) + PAUSE > jetzt then
		return
	end
	letzterVersuch[player] = jetzt
	local h = humanoidVon(player)
	if not h or h.SeatPart ~= nil then
		return
	end
	local nah = sitz:GetAttribute("Nah")
	local radius = sitz:GetAttribute("NahRadius")
	if typeof(nah) == "Vector3" and type(radius) == "number" and not Jobs.nahGenug(player, nah, radius) then
		return
	end
	if sitz.Occupant ~= nil then
		Jobs.meldung(player, "Hier sitzt schon jemand. Nimm den nächsten Platz!")
		Jobs.klang(player, "Nein")
		return
	end
	sitz:Sit(h)
	Jobs.klang(player, "Plopp")
end

local function neuerSitz(inst: Instance)
	if bekannt[inst] or not inst:IsA("Seat") then
		return
	end
	bekannt[inst] = true
	local sitz = inst :: Seat
	local prompt = sitz:FindFirstChildOfClass("ProximityPrompt")
	if not prompt then
		return
	end
	prompt.Triggered:Connect(function(player)
		local ok, fehler = pcall(einsteigen, player, sitz)
		if not ok then
			warn("[Fahrgeschaefte] " .. tostring(fehler))
		end
	end)
	-- Besetzte Plätze zeigen kein "Einsteigen"
	local function pruefe()
		prompt.Enabled = sitz.Occupant == nil
	end
	sitz:GetPropertyChangedSignal("Occupant"):Connect(pruefe)
	pruefe()
end

function Fahrgeschaefte.init()
	if gestartet then
		return
	end
	gestartet = true
	-- Die Welt (und damit die Sitze) entsteht erst nach dem Start: neue Sitze laufend dazunehmen
	CollectionService:GetInstanceAddedSignal(TAG):Connect(neuerSitz)
	for _, s in CollectionService:GetTagged(TAG) do
		neuerSitz(s)
	end
	Players.PlayerRemoving:Connect(function(player)
		letzterVersuch[player] = nil
	end)
end

return Fahrgeschaefte
