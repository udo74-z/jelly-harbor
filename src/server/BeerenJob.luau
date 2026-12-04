-- Job: Beeren-Ernte am Beerenhof
--
-- 1. Am Hofladen "Beeren pflücken": In einem zufälligen Beerenfeld werden Config.Beeren.Ziel Beeren
--    nur für diesen Spieler reif. Sie leuchten und sind größer als die anderen Beeren.
-- 2. Jede reife Beere mit "Pflücken" in den Bauch holen (sie ist durch den Gelee-Bauch zu sehen).
-- 3. Mit vollem Bauch (oder früher) zurück zum Hofladen und "Beeren abgeben": Perlen pro Beere, bei
--    vollem Bauch ein Bonus.
-- 4. Wer umplumpst, verliert ein paar Beeren. Dafür werden im Feld genauso viele neue reif.
--
-- Die Büsche (Tag "Beerenbusch", Attribute Beerenart und BeerenFarbe) und die Theke (Tag
-- "BeerenTheke") baut Beerenhof.luau. Das Festland entsteht erst nach dem Start, darum warten wir
-- mit GetInstanceAddedSignal auf die Teile.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Faehigkeiten = require(script.Parent.Faehigkeiten)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)

local BeerenJob = {}

local ART = "Beeren" -- Name dieses Jobs für Jobs.luau (Spieler-Attribut JobArt)
local TAG_BUSCH = "Beerenbusch"
local TAG_THEKE = "BeerenTheke"

-- Die drei Felder: Name für Meldungen und Symbol für die Zielmarke
local FELDER = {
	Erdbeere = { name = "Erdbeerfeld", symbol = "🍓", farbe = Color3.fromRGB(255, 90, 120) },
	Heidelbeere = { name = "Heidelbeerfeld", symbol = "🫐", farbe = Color3.fromRGB(110, 130, 255) },
	Himbeere = { name = "Himbeerfeld", symbol = "🍒", farbe = Color3.fromRGB(255, 110, 170) },
}

local REIF_GROESSE = 1.15 -- Durchmesser einer reifen Beere (Deko-Beeren sind 0.6 bis 0.75)
local BAUCH_GROESSE = 0.42 -- Durchmesser einer Beere im Bauch
local PFLUECK_ABSTAND = 10 -- Studs: so nah muss man an der reifen Beere stehen
-- Reichweite der Prompts an Theke (10) und Beere (8): so viel kürzer ist der echte Laufweg als die Luftlinie
local PROMPT_REICHWEITE = 18

type Ernte = {
	art: string, -- "Erdbeere", "Heidelbeere" oder "Himbeere"
	reife: { BasePart }, -- reife Beeren im Feld, die nur dieser Spieler pflücken kann
	an: { [BasePart]: BasePart }, -- reife Beere -> Busch, an dem sie hängt
	bauch: { BasePart }, -- Beeren im Bauch (kleine Kugeln am LowerTorso)
	letztePflueck: number, -- os.clock() beim letzten Pflücken (am Anfang: beim Start an der Theke)
	letzterOrt: Vector3?, -- wo zuletzt gepflückt wurde (am Anfang: die Theke), für die Mindestzeiten
	naechste: BasePart?, -- reife Beere, auf die gerade die Zielmarke zeigt
}

local ernten: { [Player]: Ernte } = {}
local buesche: { [string]: { BasePart } } = {} -- Beerenart -> Büsche
local bekannt: { [Instance]: boolean } = {}
local theke: BasePart? = nil
local welt

-- Abschnitt: Kleine Helfer -----------------------------------------------------------------------

local function cfg(): { [string]: any }
	local b = (Config :: any).Beeren
	return if type(b) == "table" then b else {}
end

local function zahl(wert: any, standard: number): number
	return if type(wert) == "number" and wert == wert then wert else standard
end

local function ziel(): number
	return math.max(1, math.floor(zahl(cfg().Ziel, 8)))
end

local function maxAbstand(): number
	return zahl(cfg().MaxAbstand, 12)
end

local function gueltig(teil: Instance?): boolean
	return teil ~= nil and teil.Parent ~= nil and teil:IsDescendantOf(workspace)
end

local function feldInfo(art: string)
	return FELDER[art] or { name = "Beerenfeld", symbol = "🍓", farbe = Color3.fromRGB(255, 90, 120) }
end

-- Wo steht die Figur? (nil = keine Figur)
local function wo(player: Player): Vector3?
	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	return if wurzel and wurzel:IsA("BasePart") then wurzel.Position else nil
end

-- Abschnitt: Reife Beeren im Feld ----------------------------------------------------------------

-- Büsche einer Beerenart, die noch in der Welt stehen
local function buescheVon(art: string): { BasePart }
	local liste = {}
	for _, busch in buesche[art] or {} do
		if gueltig(busch) then
			table.insert(liste, busch)
		end
	end
	return liste
end

local pfluecken -- wird weiter unten festgelegt

-- Eine neue reife Beere für den Spieler an einem zufälligen Busch des Feldes
local function reifeBeere(player: Player, e: Ernte): boolean
	local liste = buescheVon(e.art)
	if #liste == 0 then
		return false
	end
	-- Am liebsten an einem Busch, an dem noch keine reife Beere dieses Spielers hängt
	local belegt = {}
	for _, busch in e.an do
		belegt[busch] = true
	end
	local frei = {}
	for _, busch in liste do
		if not belegt[busch] then
			table.insert(frei, busch)
		end
	end
	local busch = if #frei > 0 then frei[math.random(1, #frei)] else liste[math.random(1, #liste)]

	local farbe = feldInfo(e.art).farbe
	local f = busch:GetAttribute("BeerenFarbe")
	if typeof(f) == "Color3" then
		farbe = f:Lerp(Color3.new(1, 1, 1), 0.15) -- etwas heller als die Deko-Beeren
	end
	local beere = Instance.new("Part")
	beere.Name = "ReifeBeere"
	beere.Shape = Enum.PartType.Ball
	beere.Size = Vector3.new(REIF_GROESSE, REIF_GROESSE, REIF_GROESSE)
	beere.Color = farbe
	beere.Material = Enum.Material.Neon -- leuchtet ein wenig, ohne Lichtquelle
	beere.Anchored = true
	beere.CanCollide = false
	beere.CanQuery = false
	beere.CanTouch = false
	beere.CastShadow = false
	-- Oben auf dem Busch, etwas zur Seite (zum Weg hin sichtbar)
	local s = busch.Size
	local seite = if math.random() < 0.5 then -1 else 1
	local versatz = Vector3.new((math.random() - 0.5) * s.X * 0.5, s.Y * 0.36, seite * s.Z * 0.3)
	beere.CFrame = CFrame.new(busch.Position + versatz)
	beere:SetAttribute("Besitzer", player.UserId)
	beere:SetAttribute("NurFuerBesitzer", true) -- andere Spieler sehen die Beere nicht (Hud.luau)

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PflueckPrompt"
	prompt.ActionText = "Pflücken"
	prompt.ObjectText = "Reife " .. e.art
	prompt.HoldDuration = 0.25
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	Jobs.besitzerPrompt(prompt, player) -- nur der Besitzer sieht den Prompt
	prompt.Parent = beere
	prompt.Triggered:Connect(function(wer)
		if wer == player then
			pfluecken(player, beere)
		end
	end)
	beere.Parent = welt and welt.Ordner or workspace
	table.insert(e.reife, beere)
	e.an[beere] = busch
	return true
end

-- Zielmarke auf die nächste reife Beere (oder zum Hofladen, wenn der Bauch voll ist)
local function zielAktualisieren(player: Player, e: Ernte)
	if #e.bauch >= ziel() or #e.reife == 0 then
		e.naechste = nil
		if theke then
			Jobs.zielSetzen(player, { pos = theke.Position, name = "Hofladen", symbol = "🧺" })
		else
			Jobs.zielLoeschen(player)
		end
		return
	end
	local ich = wo(player)
	local beste, besterAbstand = nil, math.huge
	for _, b in e.reife do
		local d = if ich then (b.Position - ich).Magnitude else 0
		if d < besterAbstand then
			beste, besterAbstand = b, d
		end
	end
	if beste and (beste ~= e.naechste or player:GetAttribute("JobZielName") ~= "Reife Beeren") then
		e.naechste = beste
		Jobs.zielSetzen(player, { pos = beste.Position, name = "Reife Beeren", symbol = feldInfo(e.art).symbol })
	end
end

local function hinweisAktualisieren(player: Player, e: Ernte)
	local n = #e.bauch
	if n >= ziel() then
		Jobs.hinweis(player, string.format("Bring die Beeren zum Hofladen (%d/%d)", n, ziel()))
	else
		Jobs.hinweis(player, string.format("Pflücke reife Beeren: %d/%d", n, ziel()))
	end
end

-- Reife Beere aus der Liste nehmen und wegräumen
local function reifeWeg(e: Ernte, beere: BasePart)
	local i = table.find(e.reife, beere)
	if i then
		table.remove(e.reife, i)
	end
	e.an[beere] = nil
	if e.naechste == beere then
		e.naechste = nil
	end
	beere:Destroy()
end

-- Abschnitt: Beeren im Bauch ---------------------------------------------------------------------

-- Kleine Beere in den Bauch (an LowerTorso, wie das Kurier-Paket), zufällig verteilt
local function inDenBauch(player: Player, e: Ernte, farbe: Color3): boolean
	local character = player.Character
	local bauch = character and character:FindFirstChild("LowerTorso")
	if not bauch or not bauch:IsA("BasePart") then
		return false
	end
	local b = Instance.new("Part")
	b.Name = "BauchBeere"
	b.Shape = Enum.PartType.Ball
	b.Size = Vector3.new(BAUCH_GROESSE, BAUCH_GROESSE, BAUCH_GROESSE)
	b.Color = farbe
	b.Material = Enum.Material.SmoothPlastic
	b.Anchored = false
	b.CanCollide = false
	b.CanQuery = false
	b.CanTouch = false
	b.Massless = true
	b.CastShadow = false
	local versatz = CFrame.new((math.random() - 0.5) * 0.7, -0.45 + math.random() * 0.5, -0.1 - math.random() * 0.35)
	b.CFrame = bauch.CFrame * versatz
	local weld = Instance.new("Weld")
	weld.Part0 = bauch
	weld.Part1 = b
	weld.C0 = versatz
	weld.Parent = b
	b.Parent = character
	table.insert(e.bauch, b)
	Jobs.bauchFenster(character, true)
	return true
end

-- Beeren fliegen aus dem Bauch (nur zum Anschauen, nach 2 Sekunden sind sie weg)
local function herausfliegen(player: Player, b: BasePart)
	local character = player.Character
	local bauch = character and character:FindFirstChild("LowerTorso")
	local von = if bauch and bauch:IsA("BasePart") then bauch.Position else b.Position
	local flug = Instance.new("Part")
	flug.Name = "FliegendeBeere"
	flug.Shape = Enum.PartType.Ball
	flug.Size = b.Size * 1.3
	flug.Color = b.Color
	flug.Material = Enum.Material.SmoothPlastic
	flug.CanCollide = true
	flug.CanQuery = false
	flug.CanTouch = false
	flug.CastShadow = false
	flug.CFrame = CFrame.new(von + Vector3.new(0, 0.5, 0))
	flug.Parent = welt and welt.Ordner or workspace
	flug.AssemblyLinearVelocity = Vector3.new(math.random(-14, 14), math.random(22, 32), math.random(-14, 14))
	task.delay(2, function()
		flug:Destroy()
	end)
end

-- Abschnitt: Ende --------------------------------------------------------------------------------

local function beenden(player: Player)
	local e = ernten[player]
	if e then
		for _, beere in table.clone(e.reife) do
			reifeWeg(e, beere)
		end
		local character = nil
		for _, b in e.bauch do
			character = character or b.Parent
			b:Destroy()
		end
		table.clear(e.bauch)
		local figur = player.Character
		if figur then
			Jobs.bauchFenster(figur, false)
		end
		if character and character ~= figur and character:IsA("Model") then
			Jobs.bauchFenster(character, false)
		end
	end
	ernten[player] = nil
	Jobs.anzeigeLoeschen(player)
	Jobs.beenden(player, ART)
end

-- Abschnitt: Pflücken, Umplumpsen, Abgeben -------------------------------------------------------

pfluecken = function(player: Player, beere: BasePart)
	local e = ernten[player]
	if not e or not table.find(e.reife, beere) then
		return
	end
	if #e.bauch >= ziel() then
		Jobs.meldung(player, "Dein Bauch ist schon voll! Bring die Beeren zum Hofladen.")
		Jobs.klang(player, "Nein")
		return
	end
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, beere.Position, PFLUECK_ABSTAND) then
		return
	end
	-- Schutz vor Tricks: nicht schneller von Beere zu Beere (bzw. von der Theke) als ein ehrlicher Glibb
	local von = e.letzterOrt
	local minZeit = if von
		then math.max(0, (beere.Position - von).Magnitude - PROMPT_REICHWEITE) / Jobs.tempoFuer(player)
		else 0
	if os.clock() - e.letztePflueck < minZeit then
		Jobs.meldung(player, "Hoppla, zu schnell! Kurz verschnaufen und nochmal.")
		Jobs.klang(player, "Nein")
		return
	end
	local farbe = beere.Color
	local ort = beere.Position
	reifeWeg(e, beere)
	if not inDenBauch(player, e, farbe) then
		return
	end
	e.letztePflueck = os.clock()
	e.letzterOrt = ort
	local n = #e.bauch
	Jobs.klang(player, "Pflueck", n)
	hinweisAktualisieren(player, e)
	zielAktualisieren(player, e)
	if n >= ziel() then
		Jobs.meldung(player, "Bauch voll! Bring die Beeren zum Hofladen.")
	end
end

-- Umplumpsen: ein paar Beeren fliegen heraus, im Feld werden genauso viele neue reif
local function verlieren(player: Player, e: Ernte)
	local imBauch = #e.bauch
	if imBauch == 0 then
		return
	end
	-- Gummi-Körper: Manchmal bleiben die Beeren drin
	local chance = Faehigkeiten.halteChance(player)
	if chance > 0 and math.random() < chance then
		Jobs.meldung(player, "Gummi-Bauch hält die Beeren!")
		return
	end
	local anzahl = math.clamp(math.floor(zahl(cfg().Verlust, 3)), 1, imBauch)
	for _ = 1, anzahl do
		local b = table.remove(e.bauch)
		if b then
			pcall(herausfliegen, player, b)
			b:Destroy()
		end
	end
	if #e.bauch == 0 then
		Jobs.bauchFenster(player.Character, false)
	end
	for _ = 1, anzahl do
		reifeBeere(player, e)
	end
	Jobs.klang(player, "Plopp")
	Jobs.meldung(
		player,
		if anzahl == 1
			then "Plopp! Eine Beere ist rausgeflutscht. Im Feld ist eine neue reif geworden."
			else string.format("Plopp! %d Beeren sind rausgeflutscht. Im Feld sind neue reif geworden.", anzahl)
	)
	hinweisAktualisieren(player, e)
	zielAktualisieren(player, e)
end

-- Prompt "Beeren pflücken" an der Theke: die Ernte beginnt
local function starten(player: Player, stelle: BasePart)
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, stelle.Position, maxAbstand()) then
		return
	end
	if ernten[player] then
		Jobs.meldung(player, "Du pflückst schon! Bring deine Beeren hierher, wenn der Bauch voll ist.")
		Jobs.klang(player, "Nein")
		return
	end
	-- Felder mit Büschen (das Festland ist vielleicht noch nicht fertig)
	local felder = {}
	for art in FELDER do
		if #buescheVon(art) > 0 then
			table.insert(felder, art)
		end
	end
	table.sort(felder) -- gleiche Reihenfolge auf jedem Server
	if #felder == 0 then
		Jobs.meldung(player, "Die Beeren sind noch nicht reif. Schau gleich nochmal vorbei!")
		Jobs.klang(player, "Nein")
		return
	end
	-- Ein Job pro Spieler: läuft ein anderer, gibt es zuerst nur eine Warnung (siehe Jobs.luau)
	if not Jobs.beginnen(player, ART) then
		return
	end
	local e: Ernte = {
		art = felder[math.random(1, #felder)],
		reife = {},
		an = {},
		bauch = {},
		letztePflueck = os.clock(),
		letzterOrt = stelle.Position, -- auch der Weg von der Theke zum Feld zählt
		naechste = nil,
	}
	ernten[player] = e
	for _ = 1, ziel() do
		reifeBeere(player, e)
	end
	Jobs.klang(player, "JobStart")
	hinweisAktualisieren(player, e)
	zielAktualisieren(player, e)
	Jobs.meldung(
		player,
		string.format(
			"Beeren-Ernte! Im %s sind %d Beeren reif. Pflück sie in deinen Bauch.",
			feldInfo(e.art).name,
			#e.reife
		)
	)
end

-- Prompt "Beeren abgeben" an der Theke
local function abgeben(player: Player, stelle: BasePart)
	local e = ernten[player]
	if not e then
		Jobs.meldung(player, 'Du hast gerade keine Beeren. Fang hier mit "Beeren pflücken" an!')
		Jobs.klang(player, "Nein")
		return
	end
	local n = #e.bauch
	if n == 0 then
		Jobs.meldung(player, "Dein Bauch ist noch leer. Pflück zuerst reife Beeren im Feld!")
		Jobs.klang(player, "Nein")
		return
	end
	-- Schutz vor Tricks: nah genug dran und nicht schneller als ein ehrlicher Glibb laufen kann
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, stelle.Position, maxAbstand()) then
		return
	end
	local weg = if e.letzterOrt then (stelle.Position - e.letzterOrt).Magnitude else 0
	if os.clock() - e.letztePflueck < math.max(0, weg - PROMPT_REICHWEITE) / Jobs.tempoFuer(player) then
		Jobs.meldung(player, "Hoppla, zu schnell! Kurz verschnaufen und nochmal.")
		Jobs.klang(player, "Nein")
		return
	end

	local voll = n >= ziel()
	local bonus = if voll then math.floor(zahl(cfg().VollBonus, 20)) else 0
	local lohn = n * math.floor(zahl(cfg().LohnProBeere, 6))
	PlayerData.addPerlen(player, lohn + bonus)
	Jobs.klang(player, "Abgeliefert", lohn + bonus)
	if bonus > 0 then
		Jobs.klang(player, "Bonus", bonus)
		Jobs.meldung(player, string.format("Voller Bauch! +%d Perlen (davon %d Voll-Bonus)", lohn + bonus, bonus))
	elseif n == 1 then
		Jobs.meldung(player, string.format("Danke für die Beere! +%d Perlen", lohn))
	else
		Jobs.meldung(player, string.format("Danke für %d Beeren! +%d Perlen", n, lohn))
	end
	beenden(player)
end

-- Abschnitt: Büsche und Theke finden (das Festland kommt erst nach dem Start) --------------------

local function neuerBusch(busch: Instance)
	if bekannt[busch] or not busch:IsA("BasePart") then
		return
	end
	local art = busch:GetAttribute("Beerenart")
	if type(art) ~= "string" or FELDER[art] == nil then
		return
	end
	bekannt[busch] = true
	buesche[art] = buesche[art] or {}
	table.insert(buesche[art], busch)
end

local function neueTheke(stelle: Instance)
	if bekannt[stelle] or not stelle:IsA("BasePart") then
		return
	end
	bekannt[stelle] = true
	theke = theke or stelle
	-- Zwei Prompts an derselben Theke: der Client zeigt "Beeren pflücken" nur ohne laufende Ernte und
	-- "Beeren abgeben" nur während der Ernte (siehe Jobs.jobPrompt und Hud.luau)
	local start = Instance.new("ProximityPrompt")
	start.Name = "ErntePrompt"
	start.ActionText = "Beeren pflücken"
	start.ObjectText = "Beeren-Ernte"
	start.HoldDuration = 0.3
	start.MaxActivationDistance = 10
	start.RequiresLineOfSight = false
	Jobs.jobPrompt(start, nil, ART)
	start.Parent = stelle
	start.Triggered:Connect(function(player)
		starten(player, stelle)
	end)

	local ab = Instance.new("ProximityPrompt")
	ab.Name = "AbgabePrompt"
	ab.ActionText = "Beeren abgeben"
	ab.ObjectText = "Beeren-Ernte"
	ab.HoldDuration = 0.3
	ab.MaxActivationDistance = 10
	ab.RequiresLineOfSight = false
	Jobs.jobPrompt(ab, ART, nil)
	ab.Parent = stelle
	ab.Triggered:Connect(function(player)
		abgeben(player, stelle)
	end)
end

local function beobachte(tag: string, fn: (Instance) -> ())
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(teil)
		local ok, fehler = pcall(fn, teil)
		if not ok then
			warn("[BeerenJob] " .. tag .. ": " .. tostring(fehler))
		end
	end)
	for _, teil in CollectionService:GetTagged(tag) do
		local ok, fehler = pcall(fn, teil)
		if not ok then
			warn("[BeerenJob] " .. tag .. ": " .. tostring(fehler))
		end
	end
end

-- Abschnitt: Figur, Verlassen, Aufpassen ---------------------------------------------------------

local function beiFigur(player: Player, character: Model)
	-- Neue Figur (z. B. nach Tod): die Ernte ist vorbei
	if ernten[player] then
		beenden(player)
		Jobs.meldung(player, "Deine Beeren-Ernte wurde abgebrochen.")
	end
	character:GetAttributeChangedSignal("Ragdoll"):Connect(function()
		local e = ernten[player]
		if e and character:GetAttribute("Ragdoll") == true and player.Character == character then
			verlieren(player, e)
		end
	end)
end

-- Jede Sekunde: verschwundene Beeren ersetzen und die Zielmarke auf die nächste reife Beere setzen
local function aufpassen()
	for player, e in ernten do
		for _, beere in table.clone(e.reife) do
			if not gueltig(beere) or not gueltig(e.an[beere]) then
				reifeWeg(e, beere)
				reifeBeere(player, e)
			end
		end
		zielAktualisieren(player, e)
	end
end

-- Abschnitt: Start -------------------------------------------------------------------------------

function BeerenJob.init(w, r, Glibb)
	welt = w
	Jobs.init(r)
	-- Bei Jobs.luau anmelden: wechselt der Spieler zu einem anderen Job, werden die Beeren weggeräumt
	Jobs.registrieren(ART, {
		name = "Beeren-Ernte",
		bei = "bei der Beeren-Ernte",
		wechsel = "zur Beeren-Ernte",
		abbrechen = function(player: Player)
			beenden(player)
		end,
	})

	beobachte(TAG_BUSCH, neuerBusch)
	beobachte(TAG_THEKE, neueTheke)

	Glibb.beimSpawnen(beiFigur)
	Players.PlayerRemoving:Connect(function(player)
		beenden(player)
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			local ok, fehler = pcall(aufpassen)
			if not ok then
				warn("[BeerenJob] " .. tostring(fehler))
			end
		end
	end)
end

return BeerenJob
