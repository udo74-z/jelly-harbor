-- Drehteile: lässt auf dem Client alles drehen, was der Server mit dem Tag "Dreht" markiert hat
-- (Windmühle, Zahnräder, Riesenrad, Karussell ...).
--
-- So funktioniert es:
--   * Der Server baut alles im Winkel 0 und bewegt es nie. Er setzt am Model oder Teil die Attribute
--       Mitte    (Vector3)  Weltposition der Drehachse (fehlt sie: Pivot des Models/Teils)
--       Achse    (Vector3)  Richtung der Drehachse in der Welt (wird normiert, fehlt sie: nach oben)
--       Grad     (number)   Grad pro Sekunde, negativ = andersherum
--       Aufrecht (boolean)  optional: nur um die Achse kreisen, Ausrichtung behalten (Gondeln)
--   * Hier merken wir uns für jedes Teil seine Startlage (so wie der Server es gebaut hat) und
--     setzen jedes Bild: Lage = Drehung(Winkel) * Startlage. Der Winkel kommt aus der gemeinsamen
--     Server-Uhr (workspace:GetServerTimeNow()), dadurch sehen alle Spieler dasselbe.
--   * Mit StreamingEnabled kommen Teile später an oder verschwinden. Neue Teile werden einfach
--     dazugenommen, weggefallene vergessen. Kommt ein Teil wieder, nehmen wir seine gemerkte Startlage.
--   * Weiter als SICHTWEITE von der Kamera entfernt wird nichts bewegt (spart Rechenzeit).

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Drehteile = {}

local TAG = "Dreht"
local SICHTWEITE = 600 -- Studs um die Kamera, in denen gedreht wird
local FERN = 260 -- weiter weg als das: nur jedes zweite Bild bewegen

----------------------------------------------------------------------
-- Gemerkte Startlagen
----------------------------------------------------------------------

-- Startlage jedes Teils (und Pivot jedes Models), so wie der Server es gebaut hat.
-- "Schwache" Schlüssel: verschwindet ein Teil endgültig, vergisst Luau den Eintrag von selbst.
local startLage: { [Instance]: CFrame } = setmetatable({}, { __mode = "k" }) :: any

local function startLageVon(teil: BasePart): CFrame
	local cf = startLage[teil]
	if cf == nil then
		cf = teil.CFrame
		startLage[teil] = cf
	end
	return cf
end

local function startPivotVon(instanz: Instance): CFrame?
	local cf = startLage[instanz]
	if cf ~= nil then
		return cf
	end
	if instanz:IsA("BasePart") then
		return startLageVon(instanz)
	end
	if instanz:IsA("PVInstance") then
		local ok, pivot = pcall(function()
			return (instanz :: any):GetPivot()
		end)
		if ok and typeof(pivot) == "CFrame" then
			startLage[instanz] = pivot
			return pivot
		end
	end
	return nil
end

----------------------------------------------------------------------
-- Einträge (ein Eintrag pro markiertem Model oder Teil)
----------------------------------------------------------------------

type Eintrag = {
	instanz: Instance,
	teile: { BasePart }, -- alle bewegten Teile
	basis: { CFrame }, -- Startlage zu jedem Teil (gleicher Index)
	ziel: { CFrame }, -- wird jedes Bild neu befüllt (wiederverwendet)
	index: { [BasePart]: number },
	mitte: Vector3,
	achse: Vector3,
	grad: number,
	aufrecht: boolean,
	bezug: Vector3, -- Bezugspunkt für "Aufrecht" (Pivot bei Winkel 0)
	radius: number, -- grober Abstand des weitesten Teils von der Mitte
	verbindungen: { RBXScriptConnection },
	zuletzt: number?, -- zuletzt gesetzter Winkel (Grad), um Unnötiges zu sparen
}

local eintraege: { [Instance]: Eintrag } = {}
local liste: { Eintrag } = {} -- dieselben Einträge als Liste für die Schleife pro Bild

local function attributeLesen(e: Eintrag)
	local inst = e.instanz
	local startPivot = startPivotVon(inst)
	local mitte = inst:GetAttribute("Mitte")
	if typeof(mitte) ~= "Vector3" then
		mitte = if startPivot then startPivot.Position else Vector3.zero
	end
	local achse = inst:GetAttribute("Achse")
	if typeof(achse) ~= "Vector3" or achse.Magnitude < 1e-6 then
		achse = Vector3.yAxis
	end
	local grad = inst:GetAttribute("Grad")
	if type(grad) ~= "number" or grad ~= grad then
		grad = 0
	end
	e.mitte = mitte
	e.achse = achse.Unit
	e.grad = grad
	e.aufrecht = inst:GetAttribute("Aufrecht") == true
	e.bezug = if startPivot then startPivot.Position else mitte
	e.zuletzt = nil
end

-- Gehört dieses Teil zu einem anderen markierten Model/Teil innerhalb von e.instanz?
-- (Dann bewegt es jener Eintrag, nicht dieser.)
local function gehoertWoandersHin(e: Eintrag, teil: Instance): boolean
	local p: Instance? = teil
	while p and p ~= e.instanz do
		if CollectionService:HasTag(p, TAG) then
			return true
		end
		p = p.Parent
	end
	return false
end

local function teilDazu(e: Eintrag, teil: BasePart)
	if e.index[teil] or gehoertWoandersHin(e, teil) then
		return
	end
	local basis = startLageVon(teil)
	table.insert(e.teile, teil)
	table.insert(e.basis, basis)
	table.insert(e.ziel, basis)
	e.index[teil] = #e.teile
	local abstand = (basis.Position - e.mitte).Magnitude + math.max(teil.Size.X, teil.Size.Y, teil.Size.Z)
	if abstand > e.radius then
		e.radius = abstand
	end
	e.zuletzt = nil -- beim nächsten Bild sicher setzen
end

local function teilWeg(e: Eintrag, teil: Instance)
	local i = e.index[teil :: any]
	if not i then
		return
	end
	-- Lücke mit dem letzten Eintrag füllen (Reihenfolge ist egal)
	local n = #e.teile
	local letztes = e.teile[n]
	e.teile[i] = letztes
	e.basis[i] = e.basis[n]
	e.ziel[i] = e.ziel[n]
	e.index[letztes] = i
	e.teile[n] = nil
	e.basis[n] = nil
	e.ziel[n] = nil
	e.index[teil :: any] = nil
end

local function eintragWeg(instanz: Instance)
	local e = eintraege[instanz]
	if not e then
		return
	end
	eintraege[instanz] = nil
	for _, v in e.verbindungen do
		v:Disconnect()
	end
	local i = table.find(liste, e)
	if i then
		liste[i] = liste[#liste]
		liste[#liste] = nil
	end
end

local function eintragDazu(instanz: Instance)
	if eintraege[instanz] or not instanz:IsDescendantOf(Workspace) then
		return
	end
	local e: Eintrag = {
		instanz = instanz,
		teile = {},
		basis = {},
		ziel = {},
		index = {},
		mitte = Vector3.zero,
		achse = Vector3.yAxis,
		grad = 0,
		aufrecht = false,
		bezug = Vector3.zero,
		radius = 0,
		verbindungen = {},
		zuletzt = nil,
	}
	attributeLesen(e)
	eintraege[instanz] = e
	table.insert(liste, e)

	if instanz:IsA("BasePart") then
		teilDazu(e, instanz)
	end
	for _, d in instanz:GetDescendants() do
		if d:IsA("BasePart") then
			teilDazu(e, d)
		end
	end

	-- später gestreamte Teile dazunehmen, weggefallene vergessen
	table.insert(
		e.verbindungen,
		instanz.DescendantAdded:Connect(function(d)
			if d:IsA("BasePart") and eintraege[instanz] == e then
				teilDazu(e, d)
			end
		end)
	)
	table.insert(
		e.verbindungen,
		instanz.DescendantRemoving:Connect(function(d)
			if eintraege[instanz] == e then
				teilWeg(e, d)
			end
		end)
	)
	-- Attribute können sich ändern (z. B. Geschwindigkeit)
	table.insert(
		e.verbindungen,
		instanz.AttributeChanged:Connect(function()
			if eintraege[instanz] == e then
				attributeLesen(e)
			end
		end)
	)
end

----------------------------------------------------------------------
-- Bewegen
----------------------------------------------------------------------

-- workspace:BulkMoveTo bewegt viele Teile auf einmal (schnell). Gibt es das nicht, Teil für Teil.
local bulkMoveTo: any = nil
do
	local ok, f = pcall(function()
		return (Workspace :: any).BulkMoveTo
	end)
	if ok and type(f) == "function" then
		bulkMoveTo = f
	end
end
local bulkModus: any = nil
pcall(function()
	bulkModus = Enum.BulkMoveMode.FireCFrameChanged
end)

local function setzeLagen(teile: { BasePart }, ziel: { CFrame })
	if bulkMoveTo and bulkModus then
		local ok = pcall(bulkMoveTo, Workspace, teile, ziel, bulkModus)
		if ok then
			return
		end
		bulkMoveTo = nil
		warn("[Drehteile] BulkMoveTo hat nicht geklappt, bewege Teile einzeln")
	end
	for i, teil in teile do
		local cf = ziel[i]
		if cf and teil.Parent then
			teil.CFrame = cf
		end
	end
end

local function bewege(e: Eintrag, jetzt: number)
	local n = #e.teile
	if n == 0 or e.grad == 0 then
		return
	end
	local grad = (jetzt * e.grad) % 360
	if e.zuletzt == grad then
		return
	end
	e.zuletzt = grad
	local drehung = CFrame.fromAxisAngle(e.achse, math.rad(grad))
	local basis, ziel = e.basis, e.ziel
	if e.aufrecht then
		-- Nur verschieben: der Bezugspunkt kreist um die Mitte, die Ausrichtung bleibt gleich
		local versatz = drehung:VectorToWorldSpace(e.bezug - e.mitte) + e.mitte - e.bezug
		for i = 1, n do
			ziel[i] = basis[i] + versatz
		end
	else
		local um = CFrame.new(e.mitte) * drehung * CFrame.new(-e.mitte)
		for i = 1, n do
			ziel[i] = um * basis[i]
		end
	end
	setzeLagen(e.teile, ziel)
end

local zeitGeht = true
local function serverZeit(): number
	if zeitGeht then
		local ok, t = pcall(function()
			return Workspace:GetServerTimeNow()
		end)
		if ok and type(t) == "number" then
			return t
		end
		zeitGeht = false
	end
	return os.clock()
end

local bildNr = 0
local function proBild()
	bildNr += 1
	local kamera = Workspace.CurrentCamera
	if not kamera then
		return
	end
	local kameraPos = kamera.CFrame.Position
	local jetzt = serverZeit()
	for _, e in liste do
		local abstand = (e.mitte - kameraPos).Magnitude - e.radius
		if abstand < SICHTWEITE then
			-- weit entfernte Dinge nur jedes zweite Bild (verteilt nach Mitte, damit nicht alle
			-- im selben Bild dran sind)
			if abstand < FERN or (bildNr + math.floor(e.mitte.X)) % 2 == 0 then
				local ok, fehler = pcall(bewege, e, jetzt)
				if not ok then
					warn("[Drehteile] " .. tostring(fehler))
					e.grad = 0 -- dieses Teil nicht weiter versuchen
				end
			end
		end
	end
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------

local gestartet = false

function Drehteile.start()
	if gestartet then
		return
	end
	gestartet = true

	for _, instanz in CollectionService:GetTagged(TAG) do
		local ok, fehler = pcall(eintragDazu, instanz)
		if not ok then
			warn("[Drehteile] " .. tostring(fehler))
		end
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(function(instanz)
		-- kurz warten, damit die Attribute und Kinder sicher da sind
		task.defer(function()
			if instanz.Parent and CollectionService:HasTag(instanz, TAG) then
				local ok, fehler = pcall(eintragDazu, instanz)
				if not ok then
					warn("[Drehteile] " .. tostring(fehler))
				end
			end
		end)
	end)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(instanz)
		eintragWeg(instanz)
	end)

	-- vor der Kamera bewegen: wer im Riesenrad sitzt, fährt mit (Figur am Sitz geschweißt), und die Kamera
	-- soll schon die neue Lage sehen, sonst ruckelt das Bild
	RunService:BindToRenderStep("Drehteile", Enum.RenderPriority.Camera.Value - 3, proBild)
end

return Drehteile
