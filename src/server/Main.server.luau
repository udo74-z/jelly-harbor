-- Startpunkt auf dem Server: baut die Welt und startet alle Systeme.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Atmosphaere = require(script.Parent.Atmosphaere)
local Bewohner = require(script.Parent.Bewohner)
local CourierJob = require(script.Parent.CourierJob)
local Faehigkeiten = require(script.Parent.Faehigkeiten)
local Glibb = require(script.Parent.Glibb)
local PlayerData = require(script.Parent.PlayerData)
local Ragdoll = require(script.Parent.Ragdoll)
local Shop = require(script.Parent.Shop)
local WorldBuilder = require(script.Parent.WorldBuilder)

-- Startet ein System. Ein Fehler wird gemeldet, hält aber die anderen Systeme nicht auf.
local function starte(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[Jelly Harbor] " .. name .. " konnte nicht starten: " .. tostring(fehler))
	end
end

-- Kommunikation zwischen Server und Client
local ordner = Instance.new("Folder")
ordner.Name = "Remotes"
local remotes = {}
for _, name in { "Ragdoll", "RagdollAnfrage", "Meldung", "ShopAktion", "ShopOeffnen" } do
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = ordner
	remotes[name] = r
end
ordner.Parent = ReplicatedStorage

-- Die Welt wird zuerst gebaut, ohne sie ergeben die Jobs keinen Sinn
local welt = WorldBuilder.bauen()

starte("Atmosphaere", Atmosphaere.init)
starte("PlayerData", PlayerData.init)
starte("Ragdoll", function()
	Ragdoll.init(remotes)
	Glibb.beimSpawnen(function(_player, character)
		Ragdoll.vorbereiten(character)
	end)
end)
starte("Faehigkeiten", function()
	Faehigkeiten.init(remotes, Glibb)
end)
starte("CourierJob", function()
	CourierJob.init(welt, remotes, Glibb)
end)
starte("Shop", function()
	Shop.init(welt, remotes)
end)
starte("Bewohner", function()
	Bewohner.init(welt, Glibb, Ragdoll)
end)
Glibb.init() -- zuletzt, damit beim ersten Spawn alles bereit ist

print("[Jelly Harbor] Server bereit")
