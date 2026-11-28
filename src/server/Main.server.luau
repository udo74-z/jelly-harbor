-- Startpunkt auf dem Server: baut die Welt und startet alle Systeme.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CourierJob = require(script.Parent.CourierJob)
local Glibb = require(script.Parent.Glibb)
local PlayerData = require(script.Parent.PlayerData)
local Ragdoll = require(script.Parent.Ragdoll)
local WorldBuilder = require(script.Parent.WorldBuilder)

-- Kommunikation zwischen Server und Client
local ordner = Instance.new("Folder")
ordner.Name = "Remotes"
local remotes = {}
for _, name in { "Ragdoll", "RagdollAnfrage", "Meldung" } do
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = ordner
	remotes[name] = r
end
ordner.Parent = ReplicatedStorage

local welt = WorldBuilder.bauen()

PlayerData.init()
Ragdoll.init(remotes)
Glibb.beimSpawnen(function(_player, character)
	Ragdoll.vorbereiten(character)
end)
CourierJob.init(welt, remotes, Glibb)
Glibb.init() -- zuletzt, damit beim ersten Spawn alles bereit ist

print("[Jelly Harbor] Server bereit")
