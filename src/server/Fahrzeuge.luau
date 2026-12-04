-- Fahrzeuge: macht gebaute Fahrzeug-Modelle fahrbar (Autos aus dem Autohaus, später auch Job-Fahrzeuge).
--
-- Benutzung (Server):
--   local auto = Fahrzeuge.erzeugen("Troepfchen", cf, player, { farbe = Color3 })
--   Fahrzeuge.entfernen(auto)
--   Fahrzeuge.beimEinsteigen(function(player, model, istFahrer) ... end)
--   Fahrzeuge.beimAussteigen(function(player, model) ... end)
--   Fahrzeuge.fahrzeugVon(player) -> Model?  (in welchem Fahrzeug sitzt der Spieler gerade?)
--
-- So fährt ein Fahrzeug (die Rechnung macht der Client des Fahrers in Client/Fahren.luau):
--   * Alle Teile hängen per Schweißung am unsichtbaren "Fahrgestell". Die Räder hängen an einem Weld mit
--     festem C0 (Attribut Basis), damit jeder Client sie drehen und einlenken kann.
--   * Ein VehicleSeat liefert nur die Eingaben (ThrottleFloat/SteerFloat, auch Handy-Stick und Gamepad).
--   * Drei Kräfte am Fahrgestell, alle zuerst aus: VectorForce "Federkraft" (hält das Auto über dem Boden),
--     LinearVelocity "Antrieb" (nur waagerecht, Plane) und AlignOrientation "Ausrichtung" (Lenkung, aufrecht).
--     Der Client des Fahrers schaltet sie ein und stellt sie jedes Bild neu: Er ist Netzwerk-Besitzer,
--     darum gelten seine Werte.
--   * Ohne Fahrer wird das Fahrgestell verankert: das Auto bleibt einfach stehen.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Automodelle = require(ReplicatedStorage.Shared.Automodelle)
local Fahrzeugtypen = require(ReplicatedStorage.Shared.Fahrzeugtypen)
local Jobs = require(script.Parent.Jobs)

local Fahrzeuge = {}

Fahrzeuge.TAG = "JellyAuto"
local RAEDER = { "RadVL", "RadVR", "RadHL", "RadHR" }
local EINSTEIGEN_ABSTAND = 16 -- Studs vom Fahrgestell (Schutz: der Prompt allein reicht nicht)
local HUPE_ABSTAND = 120 -- so weit hört man die Hupe
local HUPE_PAUSE = 0.6

type Zustand = {
	model: Model,
	typId: string,
	typ: { [string]: any },
	wurzel: BasePart,
	fahrersitz: VehicleSeat,
	sitze: { Seat | VehicleSeat },
	besitzerId: number,
	fahrer: Player?,
	verbindungen: { RBXScriptConnection },
}

local zustaende: { [Model]: Zustand } = {}
local ordner: Folder? = nil
local einsteigenListe: { (Player, Model, boolean) -> () } = {}
local aussteigenListe: { (Player, Model) -> () } = {}
local letzteHupe: { [Player]: number } = {}
local gestartet = false

local function ordnerHolen(): Folder
	local o = ordner
	if o and o.Parent then
		return o
	end
	local neu = Workspace:FindFirstChild("Fahrzeuge")
	if not (neu and neu:IsA("Folder")) then
		neu = Instance.new("Folder")
		neu.Name = "Fahrzeuge"
		neu.Parent = Workspace
	end
	ordner = neu :: Folder
	return neu :: Folder
end

local function melden(liste: { any }, ...)
	for _, fn in liste do
		local ok, fehler = pcall(fn, ...)
		if not ok then
			warn("[Fahrzeuge] Fehler in einem Ereignis: " .. tostring(fehler))
		end
	end
end

local function spielerVon(h: Humanoid?): Player?
	if not h then
		return nil
	end
	return Players:GetPlayerFromCharacter(h.Parent)
end

-- Abschnitt: Boden finden und Plätze prüfen ------------------------------------------------------

local function strahlParameter(ohne: { Instance }): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local liste = table.clone(ohne)
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(liste, p.Character)
		end
	end
	table.insert(liste, ordnerHolen())
	params.FilterDescendantsInstances = liste
	params.IgnoreWater = false
	pcall(function()
		params.RespectCanCollide = true
	end)
	return params
end

-- Höhe des Bodens (oder der Wasseroberfläche) unter einem Punkt; nil = nichts gefunden
function Fahrzeuge.bodenHoehe(pos: Vector3, ohne: { Instance }?): number?
	local start = pos + Vector3.new(0, 12, 0)
	local treffer = Workspace:Raycast(start, Vector3.new(0, -60, 0), strahlParameter(ohne or {}))
	return treffer and treffer.Position.Y or nil
end

-- Ist an dieser Stelle (Bodenmitte cf, Maße groesse) Platz für ein Fahrzeug? Figuren zählen nicht.
function Fahrzeuge.platzFrei(cf: CFrame, groesse: Vector3): boolean
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ohne = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ohne, p.Character)
		end
	end
	params.FilterDescendantsInstances = ohne
	pcall(function()
		params.RespectCanCollide = true
	end)
	local mitte = cf * CFrame.new(0, groesse.Y / 2 + 0.6, 0)
	local ok, teile = pcall(function()
		return Workspace:GetPartBoundsInBox(mitte, groesse - Vector3.new(0.4, 1.2, 0.4), params)
	end)
	if not ok then
		return true
	end
	for _, t in teile do
		if t:IsA("BasePart") and t.CanCollide and not t:IsA("Terrain") then
			return false
		end
	end
	return true
end

-- Abschnitt: Aufbauen -----------------------------------------------------------------------------

local function neuesSitzteil(klasse: string, name: string, wurzel: BasePart, lage: CFrame, model: Model): BasePart
	local s = Instance.new(klasse) :: BasePart
	s.Name = name
	s.Size = Vector3.new(2, 0.3, 2)
	s.CFrame = wurzel.CFrame * lage * CFrame.new(0, -0.15, 0)
	s.Transparency = 1
	s.Anchored = true
	s.CanCollide = false
	s.CanTouch = false -- niemand setzt sich aus Versehen, nur über den Prompt
	s.CanQuery = false
	s.Massless = true
	s.Parent = model
	return s
end

local function schweissen(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

local function kraefteBauen(wurzel: BasePart)
	local anker = Instance.new("Attachment")
	anker.Name = "Antriebspunkt"
	anker.Parent = wurzel

	pcall(function()
		local feder = Instance.new("VectorForce")
		feder.Name = "Federkraft"
		feder.Attachment0 = anker
		feder.RelativeTo = Enum.ActuatorRelativeTo.World
		feder.ApplyAtCenterOfMass = true
		feder.Force = Vector3.zero
		feder.Enabled = false
		feder.Parent = wurzel
	end)
	pcall(function()
		local antrieb = Instance.new("LinearVelocity")
		antrieb.Name = "Antrieb"
		antrieb.Attachment0 = anker
		antrieb.RelativeTo = Enum.ActuatorRelativeTo.World
		antrieb.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
		antrieb.PrimaryTangentAxis = Vector3.xAxis
		antrieb.SecondaryTangentAxis = Vector3.zAxis
		antrieb.PlaneVelocity = Vector2.zero
		antrieb.MaxForce = 1e6
		antrieb.Enabled = false
		antrieb.Parent = wurzel
	end)
	pcall(function()
		local ausrichtung = Instance.new("AlignOrientation")
		ausrichtung.Name = "Ausrichtung"
		ausrichtung.Mode = Enum.OrientationAlignmentMode.OneAttachment
		ausrichtung.Attachment0 = anker
		ausrichtung.RigidityEnabled = false
		ausrichtung.Responsiveness = Fahrzeugtypen.PHYSIK.Aufrichten
		ausrichtung.MaxTorque = 1e8
		ausrichtung.MaxAngularVelocity = 12
		ausrichtung.CFrame = wurzel.CFrame.Rotation
		ausrichtung.Enabled = false
		ausrichtung.Parent = wurzel
	end)
end

local function kraefteAus(wurzel: BasePart)
	for _, name in { "Federkraft", "Antrieb", "Ausrichtung" } do
		local k = wurzel:FindFirstChild(name)
		if k and k:IsA("Constraint") then
			k.Enabled = false
		end
	end
end

-- Abschnitt: Parken, Einsteigen, Aussteigen -------------------------------------------------------

-- Fahrgestell verankern: aufrecht, Blickrichtung behalten, auf den Boden (oder aufs Wasser) setzen
local function parken(z: Zustand)
	local w = z.wurzel
	if not w.Parent then
		return
	end
	kraefteAus(w)
	pcall(function()
		w.AssemblyLinearVelocity = Vector3.zero
		w.AssemblyAngularVelocity = Vector3.zero
	end)
	w.Anchored = true
	local cf = w.CFrame
	local blick = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
	if blick.Magnitude < 0.01 then
		blick = Vector3.new(0, 0, -1)
	end
	local pos = cf.Position
	local boden = Fahrzeuge.bodenHoehe(pos, { z.model })
	if boden and math.abs(boden - pos.Y) < 6 then
		pos = Vector3.new(pos.X, boden + (z.typ.schwebe or 0.05), pos.Z)
	end
	pcall(function()
		z.model:PivotTo(CFrame.lookAt(pos, pos + blick.Unit))
	end)
end

local function sitzWeldWeg(sitz: BasePart)
	for _, k in sitz:GetChildren() do
		if k.Name == "SeatWeld" then
			k:Destroy()
		end
	end
end

-- Stellt die Figur neben das Fahrzeug (links, sonst rechts)
local function nebenDasAuto(player: Player, z: Zustand)
	local character = player.Character
	if not character or not character.Parent or not z.wurzel.Parent then
		return
	end
	local cf = z.wurzel.CFrame
	local g = Automodelle.groesse(z.typ.modell or "")
	for _, seite in { -1, 1 } do
		local ziel = cf * Vector3.new(seite * (g.X / 2 + 2.5), 0, 0)
		local boden = Fahrzeuge.bodenHoehe(ziel, { z.model })
		if boden then
			local p = Vector3.new(ziel.X, boden + 3.2, ziel.Z)
			pcall(function()
				character:PivotTo(CFrame.lookAt(p, p + cf.LookVector * Vector3.new(1, 0, 1)))
			end)
			return
		end
	end
end

local function rauswerfen(sitz: BasePart)
	local s = sitz :: any
	local h = s.Occupant :: Humanoid?
	sitzWeldWeg(sitz)
	if h then
		h.Sit = false
	end
end

local function fahrerWechsel(z: Zustand)
	local h = z.fahrersitz.Occupant
	if h then
		local player = spielerVon(h)
		if not player or (z.besitzerId ~= 0 and player.UserId ~= z.besitzerId) then
			rauswerfen(z.fahrersitz)
			return
		end
		z.fahrer = player
		z.wurzel.Anchored = false
		pcall(function()
			z.wurzel:SetNetworkOwner(player)
		end)
		melden(einsteigenListe, player, z.model, true)
	else
		local war = z.fahrer
		z.fahrer = nil
		parken(z)
		if war then
			task.defer(nebenDasAuto, war, z)
			melden(aussteigenListe, war, z.model)
		end
	end
end

local function beifahrerWechsel(z: Zustand, sitz: Seat, vorher: { Player? })
	local h = sitz.Occupant
	if h then
		local player = spielerVon(h)
		vorher[1] = player
		if player then
			melden(einsteigenListe, player, z.model, false)
		end
	else
		local war = vorher[1]
		vorher[1] = nil
		if war then
			task.defer(nebenDasAuto, war, z)
			melden(aussteigenListe, war, z.model)
		end
	end
end

local function sitzVon(player: Player): (Zustand?, BasePart?)
	local character = player.Character
	local h = character and character:FindFirstChildOfClass("Humanoid")
	local sitz = h and h.SeatPart
	if not sitz then
		return nil, nil
	end
	local model = sitz.Parent
	local z = model and zustaende[model :: Model]
	if z then
		return z, sitz
	end
	return nil, nil
end

local function einsteigen(player: Player, z: Zustand, alsFahrer: boolean)
	local character = player.Character
	local h = character and character:FindFirstChildOfClass("Humanoid")
	if not h or h.Health <= 0 or h.SeatPart then
		return
	end
	if not Jobs.nahGenug(player, z.wurzel.Position, EINSTEIGEN_ABSTAND) then
		return
	end
	if alsFahrer then
		if z.besitzerId ~= 0 and player.UserId ~= z.besitzerId then
			Jobs.meldung(player, "Das ist nicht dein Auto. Frag, ob du mitfahren darfst!")
			Jobs.klang(player, "Nein")
			return
		end
		if z.fahrersitz.Occupant then
			Jobs.klang(player, "Nein")
			return
		end
		z.fahrersitz:Sit(h)
		Jobs.klang(player, "Plopp")
		return
	end
	for _, s in z.sitze do
		if s ~= z.fahrersitz and (s :: any).Occupant == nil then
			(s :: any):Sit(h)
			Jobs.klang(player, "Plopp")
			return
		end
	end
	Jobs.meldung(player, "Hier ist kein Platz mehr frei.")
	Jobs.klang(player, "Nein")
end

local function promptBauen(z: Zustand, besitzer: Player?)
	local punkt = Instance.new("Attachment")
	punkt.Name = "Einstieg"
	punkt.Position = Vector3.new(0, 3.2, 0)
	punkt.Parent = z.wurzel

	local fahren = Instance.new("ProximityPrompt")
	fahren.Name = "FahrenPrompt"
	fahren.ActionText = "Fahren"
	fahren.ObjectText = z.typ.name or "Auto"
	fahren.KeyboardKeyCode = Enum.KeyCode.E
	fahren.GamepadKeyCode = Enum.KeyCode.ButtonX
	fahren.HoldDuration = 0
	fahren.MaxActivationDistance = 11
	fahren.RequiresLineOfSight = false
	fahren.Parent = punkt
	if besitzer then
		Jobs.besitzerPrompt(fahren, besitzer)
	end
	fahren.Triggered:Connect(function(player)
		einsteigen(player, z, true)
	end)

	if #z.sitze > 1 then
		local mit = Instance.new("ProximityPrompt")
		mit.Name = "MitfahrenPrompt"
		mit.ActionText = "Mitfahren"
		mit.ObjectText = z.typ.name or "Auto"
		mit.KeyboardKeyCode = Enum.KeyCode.E
		mit.GamepadKeyCode = Enum.KeyCode.ButtonX
		mit.HoldDuration = 0
		mit.MaxActivationDistance = 11
		mit.RequiresLineOfSight = false
		-- der Besitzer sieht diesen Prompt nicht (Client/Fahren.luau)
		mit:SetAttribute("NichtFuer", z.besitzerId)
		mit.Parent = punkt
		mit.Triggered:Connect(function(player)
			einsteigen(player, z, false)
		end)
	end
end

local function vorbereiten(model: Model, typId: string, typ: { [string]: any }, besitzer: Player?): Zustand?
	local wurzel = model.PrimaryPart or model:FindFirstChild("Fahrgestell")
	if not (wurzel and wurzel:IsA("BasePart")) then
		warn("[Fahrzeuge] " .. typId .. ": kein Fahrgestell")
		return nil
	end
	local fahrersitzLage = wurzel:FindFirstChild("Fahrersitz")
	if not (fahrersitzLage and fahrersitzLage:IsA("Attachment")) then
		warn("[Fahrzeuge] " .. typId .. ": kein Attachment Fahrersitz")
		return nil
	end
	model.PrimaryPart = wurzel

	-- Alle Teile verankert lassen, bis alles verschweißt ist (die Lage stimmt schon)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			if d ~= wurzel then
				d.Massless = d.Name ~= "Karosserie"
			end
		end
	end
	wurzel.Massless = false
	wurzel.CanCollide = false
	local karosserie = model:FindFirstChild("Karosserie")
	if karosserie and karosserie:IsA("BasePart") then
		-- rutscht an Wänden entlang statt hängenzubleiben
		karosserie.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.05, 0, 100, 1)
	end

	-- Räder an einen Weld mit festem C0 (Clients drehen sie), Felgen und Naben an ihr Rad
	local radTeile: { [BasePart]: boolean } = {}
	for _, name in RAEDER do
		local rad = model:FindFirstChild(name)
		if rad and rad:IsA("BasePart") then
			radTeile[rad] = true
			local weld = Instance.new("Weld")
			weld.Name = "Radgelenk"
			weld.Part0 = wurzel
			weld.Part1 = rad
			weld.C0 = wurzel.CFrame:ToObjectSpace(rad.CFrame)
			weld.C1 = CFrame.new()
			weld:SetAttribute("Basis", weld.C0)
			weld.Parent = rad
			for _, k in model:GetChildren() do
				if k:IsA("BasePart") and string.sub(k.Name, 1, #name + 1) == name .. "_" then
					radTeile[k] = true
					schweissen(rad, k)
				end
			end
		end
	end

	-- Sitze
	local sitze: { Seat | VehicleSeat } = {}
	local fahrersitz = neuesSitzteil("VehicleSeat", "Fahrersitz", wurzel, fahrersitzLage.CFrame, model) :: VehicleSeat
	pcall(function()
		fahrersitz.HeadsUpDisplay = false
		fahrersitz.MaxSpeed = 0
		fahrersitz.Torque = 0
		fahrersitz.TurnSpeed = 0
	end)
	table.insert(sitze, fahrersitz)
	for i = 1, 6 do
		local a = wurzel:FindFirstChild("Beifahrer" .. i)
		if a and a:IsA("Attachment") then
			table.insert(sitze, neuesSitzteil("Seat", "Beifahrer" .. i, wurzel, a.CFrame, model) :: Seat)
		end
	end

	-- Alles andere fest ans Fahrgestell
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d ~= wurzel and not radTeile[d] then
			schweissen(wurzel, d)
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d ~= wurzel then
			d.Anchored = false
		end
	end
	kraefteBauen(wurzel)

	model:SetAttribute("Fahrzeugtyp", typId)
	model:SetAttribute("BesitzerId", if besitzer then besitzer.UserId else 0)
	model:SetAttribute("Tempo", typ.tempo)
	pcall(function()
		CollectionService:AddTag(model, Fahrzeuge.TAG)
	end)

	local z: Zustand = {
		model = model,
		typId = typId,
		typ = typ,
		wurzel = wurzel,
		fahrersitz = fahrersitz,
		sitze = sitze,
		besitzerId = if besitzer then besitzer.UserId else 0,
		fahrer = nil,
		verbindungen = {},
	}
	promptBauen(z, besitzer)
	table.insert(
		z.verbindungen,
		fahrersitz:GetPropertyChangedSignal("Occupant"):Connect(function()
			fahrerWechsel(z)
		end)
	)
	for _, s in sitze do
		if s ~= fahrersitz then
			local vorher: { Player? } = {}
			table.insert(
				z.verbindungen,
				s:GetPropertyChangedSignal("Occupant"):Connect(function()
					beifahrerWechsel(z, s :: Seat, vorher)
				end)
			)
		end
	end
	return z
end

-- Abschnitt: Öffentliche Funktionen ----------------------------------------------------------------

-- Baut ein fahrbares Fahrzeug. cf = Bodenmitte und Blickrichtung. besitzer = nur er darf fahren
-- (nil = jeder). optionen.farbe = Lackfarbe. Gibt das Model zurück (nil bei Fehler).
function Fahrzeuge.erzeugen(typId: string, cf: CFrame, besitzer: Player?, optionen: { [string]: any }?): Model?
	local typ = Fahrzeugtypen.get(typId)
	if not typ then
		warn("[Fahrzeuge] Unbekannter Fahrzeugtyp " .. tostring(typId))
		return nil
	end
	local farbe = optionen and optionen.farbe
	local start = cf * CFrame.new(0, typ.schwebe or 0.05, 0)
	local model: Model? = nil
	local ok, fehler = pcall(function()
		if type(typ.bauer) == "function" then
			model = typ.bauer(start, farbe)
		else
			model = Automodelle.bauen(typ.modell, farbe, start, nil)
		end
	end)
	if not ok or not model then
		warn("[Fahrzeuge] " .. typId .. " konnte nicht gebaut werden: " .. tostring(fehler))
		return nil
	end
	local m = model :: Model
	m.Name = (typ.name or typId) .. (if besitzer then " von " .. besitzer.Name else "")
	m.Parent = (optionen and optionen.parent) or ordnerHolen()
	local okV, z = pcall(vorbereiten, m, typId, typ, besitzer)
	if not okV or not z then
		warn("[Fahrzeuge] " .. typId .. " konnte nicht fahrbar gemacht werden: " .. tostring(z))
		m:Destroy()
		return nil
	end
	zustaende[m] = z
	m.Destroying:Connect(function()
		local zz = zustaende[m]
		zustaende[m] = nil
		if zz then
			for _, v in zz.verbindungen do
				v:Disconnect()
			end
		end
	end)
	return m
end

-- Entfernt ein Fahrzeug. Wer darin sitzt, steht danach daneben.
function Fahrzeuge.entfernen(model: Model?)
	if not model then
		return
	end
	local z = zustaende[model]
	if z then
		for _, s in z.sitze do
			local h = (s :: any).Occupant :: Humanoid?
			local player = spielerVon(h)
			rauswerfen(s)
			if player then
				nebenDasAuto(player, z)
			end
		end
		zustaende[model] = nil
		for _, v in z.verbindungen do
			v:Disconnect()
		end
	end
	model:Destroy()
end

function Fahrzeuge.beimEinsteigen(fn: (Player, Model, boolean) -> ())
	table.insert(einsteigenListe, fn)
end

function Fahrzeuge.beimAussteigen(fn: (Player, Model) -> ())
	table.insert(aussteigenListe, fn)
end

-- In welchem Fahrzeug sitzt der Spieler gerade (als Fahrer oder Mitfahrer)?
function Fahrzeuge.fahrzeugVon(player: Player): Model?
	local z = sitzVon(player)
	return z and z.model or nil
end

-- Fährt der Spieler gerade selbst?
function Fahrzeuge.istFahrer(player: Player): boolean
	local z, sitz = sitzVon(player)
	return z ~= nil and sitz == z.fahrersitz
end

-- Fahrzeugtyp eines Fahrzeugs (nil, wenn es keins von hier ist)
function Fahrzeuge.typVon(model: Model): string?
	local z = zustaende[model]
	return z and z.typId or nil
end

function Fahrzeuge.init(remotes: { [string]: RemoteEvent })
	if gestartet then
		return
	end
	gestartet = true
	ordnerHolen()
	local remote = remotes.Fahrzeug
	if remote then
		remote.OnServerEvent:Connect(function(player, daten)
			if type(daten) ~= "table" then
				return
			end
			local aktion = daten.aktion
			if aktion == "aussteigen" then
				local z, sitz = sitzVon(player)
				if z and sitz then
					rauswerfen(sitz)
				end
			elseif aktion == "hupe" then
				local jetzt = os.clock()
				if jetzt - (letzteHupe[player] or 0) < HUPE_PAUSE then
					return
				end
				letzteHupe[player] = jetzt
				local z, sitz = sitzVon(player)
				if not (z and sitz == z.fahrersitz) then
					return
				end
				local pos = z.wurzel.Position
				for _, p in Players:GetPlayers() do
					local c = p.Character
					local w = c and c:FindFirstChild("HumanoidRootPart")
					if w and w:IsA("BasePart") and (w.Position - pos).Magnitude <= HUPE_ABSTAND then
						Jobs.klang(p, "Hupe")
					end
				end
			end
		end)
	end
	Players.PlayerRemoving:Connect(function(player)
		letzteHupe[player] = nil
		for model, z in zustaende do
			if z.besitzerId == player.UserId then
				Fahrzeuge.entfernen(model)
			end
		end
	end)
end

return Fahrzeuge
