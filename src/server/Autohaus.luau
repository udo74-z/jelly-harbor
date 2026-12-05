-- Autohaus: Autos kaufen, gekaufte Autos holen und wegstellen, Lackfarbe ändern.
--
-- Der Client (Client/Autohaus.luau) schickt nur Wünsche über das Remote "Autohaus":
--   { aktion = "kaufen", id = "Troepfchen", lack = 3 }     im Autohaus, kostet Perlen
--   { aktion = "holen", id = "Troepfchen", lack = 3? }     überall (nicht im Berg, nicht auf dem Wasser)
--   { aktion = "wegstellen" }
--   { aktion = "lack", id = "Troepfchen", lack = 5 }       neue Lackfarbe (kostenlos)
-- Alles wird hier geprüft (Typen, Besitz, Perlen, Abstand, Rate-Limit).
--
-- Gespeichert wird (PlayerData): die Liste Fahrzeuge (ids) und je Auto die Lack-Nummer im
-- Fortschritt "Lack_<id>". Für die Anzeige stehen am Spieler die Attribute
--   Autos      "Troepfchen,Strandbuggy" (gekaufte Autos, kommagetrennt)
--   AutoAktiv  id des Autos, das gerade in der Welt steht (nil = keins)
--   Lack_<id>  Lack-Nummer je gekauftem Auto
-- Jeder Spieler hat höchstens ein Auto zur Zeit in der Welt.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Automodelle = require(ReplicatedStorage.Shared.Automodelle)
local Fahrzeugtypen = require(ReplicatedStorage.Shared.Fahrzeugtypen)
local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)
local Fahrzeuge = require(script.Parent.Fahrzeuge)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)

local Autohaus = {}
-- Setzt Zuhause.luau: Stellplatz vor dem eigenen Haus (CFrame am Boden, Nase zur Straße) oder nil
Autohaus.stellplatzVon = nil :: ((Player) -> CFrame?)?

local RATE_LIMIT = 0.5 -- Sekunden zwischen zwei Wünschen
local HOLEN_PAUSE = 2 -- so oft darf man ein Auto holen
local STELLPLATZ_ABSTAND = 40 -- so nah am eigenen Stellplatz kommt das Auto dorthin statt neben den Spieler
local KAUF_ABSTAND = 80 -- so nah muss man beim Kaufen an der Mitte des Autohauses sein
local ABHOL_ABSTAND = 70 -- so nah am Autohaus kommt ein geholtes Auto auf den Abholplatz
local LOBBY_AB_Z = 3000 -- der Wackelkai (Lobby) liegt in Studio weit im Süden (LobbyBau.MITTE z 4200)

local info: { [string]: any }? = nil
local aktiv: { [Player]: Model } = {}
local letzteAktion: { [Player]: number } = {}
local letztesHolen: { [Player]: number } = {}

local function lackVon(player: Player, id: string): number
	local typ = Fahrzeugtypen.get(id)
	local n = PlayerData.getFortschritt(player, "Lack_" .. id)
	if n >= 1 and n <= #Fahrzeugtypen.LACKE then
		return n
	end
	return typ and typ.standardLack or 1
end

local function attributeSetzen(player: Player)
	if not player.Parent then
		return
	end
	local liste = {}
	for _, id in PlayerData.getFahrzeuge(player) do
		if Fahrzeugtypen.get(id) then
			table.insert(liste, id)
			player:SetAttribute("Lack_" .. id, lackVon(player, id))
		end
	end
	player:SetAttribute("Autos", table.concat(liste, ","))
end

local function gueltigeLack(wert: any): number?
	if
		type(wert) == "number"
		and wert == wert
		and wert == math.floor(wert)
		and wert >= 1
		and wert <= #Fahrzeugtypen.LACKE
	then
		return wert
	end
	return nil
end

local function wurzelVon(player: Player): BasePart?
	local c = player.Character
	local w = c and c:FindFirstChild("HumanoidRootPart")
	if w and w:IsA("BasePart") then
		return w
	end
	return nil
end

local function wegstellen(player: Player)
	local m = aktiv[player]
	aktiv[player] = nil
	if m then
		Fahrzeuge.entfernen(m)
	end
	if player.Parent then
		player:SetAttribute("AutoAktiv", nil)
	end
end

-- Boden unter einem Punkt mit Material (für die Wasser-Prüfung)
local function bodenTreffer(pos: Vector3): RaycastResult?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ohne = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ohne, p.Character)
		end
	end
	local ordner = Workspace:FindFirstChild("Fahrzeuge")
	if ordner then
		table.insert(ohne, ordner)
	end
	params.FilterDescendantsInstances = ohne
	params.IgnoreWater = false
	pcall(function()
		params.RespectCanCollide = true
	end)
	return Workspace:Raycast(pos + Vector3.new(0, 8, 0), Vector3.new(0, -30, 0), params)
end

-- Freier Platz neben dem Spieler (rechts, links, vorne, hinten). nil + Grund, wenn es keinen gibt.
local function platzBeimSpieler(player: Player, modell: string): (CFrame?, string?)
	local w = wurzelVon(player)
	if not w then
		return nil, "Dein Glibb ist gerade nicht da."
	end
	local pos = w.Position
	if pos.Z > LOBBY_AB_Z then
		return nil, "Auf dem Wackelkai gibt es keine Autos. Fahr erst mit der Fähre los!"
	end
	if Weltkarte.imHohlraum(pos.X, pos.Y, pos.Z) then
		return nil, "Im Berg ist kein Platz für ein Auto."
	end
	local blick = Vector3.new(w.CFrame.LookVector.X, 0, w.CFrame.LookVector.Z)
	blick = if blick.Magnitude > 0.01 then blick.Unit else Vector3.new(0, 0, -1)
	local rechts = blick:Cross(Vector3.yAxis)
	local g = Automodelle.groesse(modell)
	local fuesse = pos.Y - 3
	local wasser = false
	for _, versatz in
		{
			rechts * (g.X / 2 + 3.5),
			-rechts * (g.X / 2 + 3.5),
			blick * (g.Z / 2 + 3.5),
			-blick * (g.Z / 2 + 3.5),
			rechts * (g.X / 2 + 9),
			-rechts * (g.X / 2 + 9),
		}
	do
		local p = pos + versatz
		local t = bodenTreffer(Vector3.new(p.X, fuesse, p.Z))
		if t then
			if t.Material == Enum.Material.Water then
				wasser = true
			elseif math.abs(t.Position.Y - fuesse) < 5 then
				local boden = Vector3.new(p.X, t.Position.Y, p.Z)
				local cf = CFrame.lookAt(boden, boden + blick)
				if Fahrzeuge.platzFrei(cf, g) then
					return cf, nil
				end
			end
		end
	end
	if wasser then
		return nil, "Auf dem Wasser kann dein Auto nicht abgestellt werden."
	end
	return nil, "Hier ist kein Platz für dein Auto. Geh ein Stück auf eine freie Fläche!"
end

local function platzAmAutohaus(modell: string): CFrame?
	local i = info
	if not i or type(i.abholplaetze) ~= "table" then
		return nil
	end
	local g = Automodelle.groesse(modell)
	for _, cf in i.abholplaetze do
		if Fahrzeuge.platzFrei(cf, g) then
			return cf
		end
	end
	return nil
end

local function amAutohaus(player: Player, abstand: number): boolean
	local i = info
	return i ~= nil and typeof(i.mitte) == "Vector3" and Jobs.nahGenug(player, i.mitte, abstand)
end

-- Auto in die Welt stellen. Liefert true, wenn es geklappt hat.
local function holen(player: Player, id: string, lack: number?, leise: boolean?): boolean
	local typ = Fahrzeugtypen.get(id)
	if not typ or not PlayerData.hatFahrzeug(player, id) then
		return false
	end
	local jetzt = os.clock()
	if jetzt - (letztesHolen[player] or 0) < HOLEN_PAUSE then
		Jobs.meldung(player, "Einen Moment, dein Auto kommt gleich!")
		return false
	end
	if Fahrzeuge.istFahrer(player) then
		Jobs.meldung(player, "Steig erst aus, dann kannst du ein anderes Auto holen.")
		Jobs.klang(player, "Nein")
		return false
	end
	if lack then
		PlayerData.setFortschritt(player, "Lack_" .. id, lack)
		player:SetAttribute("Lack_" .. id, lack)
	end
	local cf: CFrame? = nil
	local grund: string? = nil
	local amHaus = amAutohaus(player, ABHOL_ABSTAND)
	-- das alte Auto zuerst weg, sonst steht es dem neuen im Weg
	wegstellen(player)
	if amHaus then
		cf = platzAmAutohaus(typ.modell)
	end
	-- Am eigenen Zuhause (Zuhause.luau) kommt das Auto auf den Stellplatz vor dem Haus
	local amZuhause = false
	if not cf and Autohaus.stellplatzVon then
		local ok, sp = pcall(Autohaus.stellplatzVon, player)
		local w = wurzelVon(player)
		if
			ok
			and typeof(sp) == "CFrame"
			and w
			and (w.Position - sp.Position).Magnitude < STELLPLATZ_ABSTAND
			and Fahrzeuge.platzFrei(sp, Automodelle.groesse(typ.modell))
		then
			cf = sp
			amZuhause = true
		end
	end
	if not cf then
		cf, grund = platzBeimSpieler(player, typ.modell)
	end
	if not cf then
		Jobs.meldung(player, grund or "Hier ist kein Platz für dein Auto.")
		Jobs.klang(player, "Nein")
		return false
	end
	letztesHolen[player] = jetzt
	local farbe = Fahrzeugtypen.lack(lackVon(player, id))
	local model = Fahrzeuge.erzeugen(id, cf :: CFrame, player, { farbe = farbe })
	if not model then
		Jobs.meldung(player, "Dein Auto konnte nicht gebaut werden. Versuch es gleich noch einmal!")
		return false
	end
	aktiv[player] = model
	player:SetAttribute("AutoAktiv", id)
	model.Destroying:Connect(function()
		if aktiv[player] == model then
			aktiv[player] = nil
			if player.Parent then
				player:SetAttribute("AutoAktiv", nil)
			end
		end
	end)
	if not leise then
		Jobs.klang(player, "Plopp") -- nach einem Kauf klingt schon "Gekauft"
	end
	-- nach einem Kauf (leise) gleich mit Glückwunsch, damit es eine Meldung bleibt
	local vorne = if leise then "Glückwunsch zu deinem " .. typ.name .. "! Es" else typ.name
	Jobs.meldung(
		player,
		if amHaus
			then vorne .. " steht für dich bereit! Drück E zum Einsteigen."
			elseif amZuhause then vorne .. " steht auf deinem Stellplatz. Drück E zum Einsteigen!"
			else vorne .. " steht neben dir. Drück E zum Einsteigen!"
	)
	return true
end

local function kaufen(player: Player, id: string, lack: number?)
	local typ = Fahrzeugtypen.get(id)
	if not typ or type(typ.preis) ~= "number" then
		return
	end
	if not PlayerData.get(player) then
		Jobs.meldung(player, "Dein Spielstand lädt noch. Versuch es gleich noch einmal!")
		return
	end
	if not amAutohaus(player, KAUF_ABSTAND) then
		Jobs.meldung(player, "Autos kaufst du im Autohaus.")
		Jobs.klang(player, "Nein")
		return
	end
	if PlayerData.hatFahrzeug(player, id) then
		Jobs.meldung(player, typ.name .. " gehört dir schon!")
		holen(player, id, lack)
		return
	end
	local preis = typ.preis
	local perlen = PlayerData.getPerlen(player)
	if perlen < preis or not PlayerData.ausgeben(player, preis) then
		Jobs.meldung(player, string.format("Dir fehlen noch %d Perlen für %s.", preis - perlen, typ.name))
		Jobs.klang(player, "Nein")
		return
	end
	PlayerData.fahrzeugDazu(player, id)
	PlayerData.setFortschritt(player, "Lack_" .. id, lack or typ.standardLack or 1)
	attributeSetzen(player)
	Jobs.klang(player, "Gekauft")
	task.spawn(function()
		pcall(PlayerData.speichernJetzt, player)
	end)
	letztesHolen[player] = 0
	if not holen(player, id, nil, true) then
		Jobs.meldung(player, "Glückwunsch zu deinem " .. typ.name .. "! Hol es mit „Meine Autos“ (Taste V).")
	end
end

local function lackAendern(player: Player, id: string, lack: number)
	if not PlayerData.hatFahrzeug(player, id) then
		return
	end
	PlayerData.setFortschritt(player, "Lack_" .. id, lack)
	player:SetAttribute("Lack_" .. id, lack)
	-- Steht dieses Auto gerade leer in der Welt: an derselben Stelle neu lackiert hinstellen
	local m = aktiv[player]
	if m and m:GetAttribute("Fahrzeugtyp") == id and not Fahrzeuge.fahrzeugVon(player) then
		local sitz = m:FindFirstChild("Fahrersitz")
		local besetzt = false
		for _, d in m:GetChildren() do
			if (d:IsA("Seat") or d:IsA("VehicleSeat")) and d.Occupant then
				besetzt = true
			end
		end
		if sitz and not besetzt and m.PrimaryPart then
			local cf = m.PrimaryPart.CFrame
			local blick = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
			local boden = cf.Position - Vector3.new(0, (Fahrzeugtypen.get(id) or {}).schwebe or 0.05, 0)
			aktiv[player] = nil
			Fahrzeuge.entfernen(m)
			local neu = Fahrzeuge.erzeugen(
				id,
				CFrame.lookAt(boden, boden + blick),
				player,
				{ farbe = Fahrzeugtypen.lack(lack) }
			)
			if neu then
				aktiv[player] = neu
				player:SetAttribute("AutoAktiv", id)
				neu.Destroying:Connect(function()
					if aktiv[player] == neu then
						aktiv[player] = nil
						if player.Parent then
							player:SetAttribute("AutoAktiv", nil)
						end
					end
				end)
			else
				player:SetAttribute("AutoAktiv", nil)
			end
		end
	end
	Jobs.klang(player, "Plopp")
end

-- Ein gekauftes Auto holen (wie "Holen" unter Meine Autos), z. B. vom Stellplatz am Zuhause aus
function Autohaus.holen(player: Player, id: string): boolean
	return holen(player, id)
end

function Autohaus.init(welt: { [string]: any }, remotes: { [string]: RemoteEvent })
	info = welt and welt.Autohaus or nil
	PlayerData.beimLaden(attributeSetzen)
	local remote = remotes.Autohaus
	if remote then
		remote.OnServerEvent:Connect(function(player, daten)
			if type(daten) ~= "table" then
				return
			end
			local jetzt = os.clock()
			if jetzt - (letzteAktion[player] or 0) < RATE_LIMIT then
				return
			end
			letzteAktion[player] = jetzt
			local aktion = daten.aktion
			local id = daten.id
			local lack = gueltigeLack(daten.lack)
			if aktion == "wegstellen" then
				if Fahrzeuge.istFahrer(player) then
					Jobs.meldung(player, "Steig erst aus, dann kannst du dein Auto wegstellen.")
					return
				end
				if aktiv[player] then
					wegstellen(player)
					Jobs.klang(player, "Plopp")
				end
				return
			end
			if type(id) ~= "string" or not Fahrzeugtypen.get(id) then
				return
			end
			if aktion == "kaufen" then
				kaufen(player, id, lack)
			elseif aktion == "holen" then
				holen(player, id, lack)
			elseif aktion == "lack" and lack then
				lackAendern(player, id, lack)
			end
		end)
	end
	Players.PlayerRemoving:Connect(function(player)
		wegstellen(player)
		letzteAktion[player] = nil
		letztesHolen[player] = nil
	end)
end

return Autohaus
