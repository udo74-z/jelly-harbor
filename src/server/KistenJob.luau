-- Job: Kisten-Schicht in den Wabbel-Werken
--
-- 1. Am Ende des Förderbands (Kistenausgabe) "Kiste nehmen": die Schicht beginnt, der Glibb trägt
--    eine Gelee-Kiste vor dem Bauch.
-- 2. Die Kiste zur Laderampe 2 der großen Halle bringen und dort "Kiste abladen". Jede Kiste bringt
--    Perlen, die Kiste landet auf dem Stapel auf der Palette.
-- 3. Nach Config.Kisten.Schicht Kisten ist die Schicht geschafft: Schicht-Bonus, der Job ist zu Ende.
-- 4. Wer unterwegs umplumpst, lässt die Kiste fallen. Sie kann wieder aufgehoben werden. Fällt sie
--    ins Wasser oder bleibt sie zu lange liegen, ist sie weg: dann am Förderband eine neue holen.
--
-- Die beiden Stellen baut WabbelWerke.luau (Tags "KistenAusgabe" und "KistenAnnahme"). Das Festland
-- entsteht erst nach dem Start, darum warten wir mit GetInstanceAddedSignal auf die Teile.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Faehigkeiten = require(script.Parent.Faehigkeiten)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)

local KistenJob = {}

local ART = "Kisten" -- Name dieses Jobs für Jobs.luau (Spieler-Attribut JobArt)
local TAG_AUSGABE = "KistenAusgabe"
local TAG_ANNAHME = "KistenAnnahme"
local SYMBOL = "📦"

-- Lage der Kiste vor der Brust (an UpperTorso): etwas tiefer und vor der Gelee-Hülle
local TRAGE_VERSATZ = CFrame.new(0, -0.45, -1.45)
local KISTE = Vector3.new(1.7, 1.25, 1.35) -- Größe einer Gelee-Kiste (wie die Deko in WabbelWerke.luau)
local FARBE = {
	Holz = Color3.fromRGB(250, 228, 196),
	Band = Color3.fromRGB(255, 150, 190),
	Gelee = Color3.fromRGB(255, 120, 165),
}
local MAX_STAPEL = 6 -- so viele abgeladene Kisten bleiben auf der Palette liegen

type Schicht = {
	kiste: BasePart?, -- die Kiste, die der Spieler gerade hat (getragen oder am Boden)
	traegt: boolean, -- true = Kiste vor dem Bauch
	verloren: boolean, -- true = Kiste liegt irgendwo herum
	verlorenSeit: number,
	geliefert: number, -- abgeladene Kisten in dieser Schicht
	start: number, -- os.clock() beim Nehmen der aktuellen Kiste am Förderband
	weg: number, -- Luftlinie vom Nehmen bis zur Annahme (Studs)
}

-- Reichweite der beiden Prompts (je 10 Studs): so viel kürzer ist der echte Laufweg als die Luftlinie
local PROMPT_REICHWEITE = 20

local schichten: { [Player]: Schicht } = {}
local letzteAbgabe: { [Player]: number } = {} -- os.clock() beim letzten Abladen (auch über die Schicht hinaus)
local ausgabe: BasePart? = nil -- Tisch am Förderband
local annahme: BasePart? = nil -- Palette auf der Laderampe
local stapel: { BasePart } = {} -- abgeladene Kisten auf der Palette (älteste zuerst)
local stapelZahl = 0 -- wie viele Kisten insgesamt abgeladen wurden (für den nächsten Platz)
local welt
local beiSchicht: { (Player) -> () } = {} -- Rückrufe für "Schicht geschafft" (KistenJob.beiSchichtGeschafft)

-- Abschnitt: Kleine Helfer -----------------------------------------------------------------------

local function cfg(): { [string]: any }
	local k = (Config :: any).Kisten
	return if type(k) == "table" then k else {}
end

local function zahl(wert: any, standard: number): number
	return if type(wert) == "number" and wert == wert then wert else standard
end

local function schichtLaenge(): number
	return math.max(1, math.floor(zahl(cfg().Schicht, 5)))
end

local function maxAbstand(): number
	return zahl(cfg().MaxAbstand, 12)
end

local function gueltig(teil: BasePart?): boolean
	return teil ~= nil and teil.Parent ~= nil and teil:IsDescendantOf(workspace)
end

-- "(2/5)" für den Hinweis: die Kiste, um die es gerade geht
local function zaehler(s: Schicht): string
	return string.format("(%d/%d)", math.min(s.geliefert + 1, schichtLaenge()), schichtLaenge())
end

-- Ziel: zur Laderampe (Kiste getragen) oder zum Förderband (Kiste holen)
local function zielLaderampe(player: Player)
	if annahme then
		Jobs.zielSetzen(player, { pos = annahme.Position, name = "Laderampe", symbol = SYMBOL })
	else
		Jobs.zielLoeschen(player)
	end
end

local function zielFoerderband(player: Player)
	if ausgabe then
		Jobs.zielSetzen(player, { pos = ausgabe.Position, name = "Förderband", symbol = SYMBOL })
	else
		Jobs.zielLoeschen(player)
	end
end

-- Abschnitt: Die Kiste ---------------------------------------------------------------------------

-- Eine Teil-Einstellung für alles, was am Glibb hängt: stört nicht beim Laufen
local function nurDeko(p: BasePart)
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
end

local function teil(name: string, groesse: Vector3, farbe: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = groesse
	p.Color = farbe
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	nurDeko(p)
	return p
end

-- Neue Gelee-Kiste: helles Holz, rosa Klebeband, vorne ein Gelee-Fenster. Die Kleinteile hängen mit
-- einem Weld "KistenTeil" (fester Abstand im C0) am Kistenkörper, bewegt wird nur der Körper.
-- Kein WeldConstraint: Die Kiste entsteht außerhalb der Welt, ein WeldConstraint merkt sich den Abstand
-- erst in der Welt und Band und Fenster blieben am Ursprung hängen. Der Weld steckt im Kleinteil, nicht
-- im Körper: So räumt loesen() (löscht die Welds direkt im Körper) ihn nie weg.
local function neueKiste(): Part
	local koerper = teil("GeleeKiste", KISTE, FARBE.Holz, Enum.Material.WoodPlanks)
	local band =
		teil("Klebeband", Vector3.new(0.42, KISTE.Y + 0.04, KISTE.Z + 0.04), FARBE.Band, Enum.Material.SmoothPlastic)
	local fenster = teil("Geleefenster", Vector3.new(0.5, 0.55, 0.06), FARBE.Gelee, Enum.Material.Glass)
	fenster.Transparency = 0.25
	for _, k in { { band, CFrame.new() }, { fenster, CFrame.new(-0.5, 0.05, -KISTE.Z / 2 - 0.02) } } do
		local kind, versatz = k[1], k[2]
		kind.CFrame = koerper.CFrame * versatz
		local w = Instance.new("Weld")
		w.Name = "KistenTeil"
		w.Part0 = koerper
		w.Part1 = kind
		w.C0 = versatz
		w.Parent = kind
		kind.Parent = koerper
	end
	return koerper
end

-- Kiste an eine Lage setzen, die Kleinteile gleich mit (eine neue Kiste ist noch nicht in der Welt, dort
-- bewegt der Körper sie nicht mit). Nur aufrufen, solange die Kiste nicht am Glibb hängt (loesen() vorher).
local function kisteHinsetzen(k: BasePart, lage: CFrame)
	k.CFrame = lage
	for _, kind in k:GetChildren() do
		local w = kind:FindFirstChild("KistenTeil")
		if kind:IsA("BasePart") and w and w:IsA("Weld") then
			kind.CFrame = lage * w.C0
		end
	end
end

-- Alles, was die Kiste mit dem Glibb oder dem Boden verbindet, entfernen (Trage-Weld, Prompt)
local function loesen(kiste: BasePart)
	for _, kind in kiste:GetChildren() do
		if kind:IsA("Weld") or kind:IsA("ProximityPrompt") then
			kind:Destroy()
		end
	end
end

-- Kiste wegräumen (mit allen Kleinteilen)
local function kisteWeg(s: Schicht)
	local k = s.kiste
	s.kiste = nil
	s.traegt = false
	s.verloren = false
	if k then
		k:Destroy()
	end
end

local function beenden(player: Player)
	local s = schichten[player]
	if s then
		kisteWeg(s)
	end
	schichten[player] = nil
	Jobs.anzeigeLoeschen(player)
	Jobs.beenden(player, ART)
end

-- Kiste vor die Brust des Glibbs hängen. Bei einer neuen Kiste: weg = Luftlinie von hier bis zur
-- Annahme. Beim Wiederaufheben bleiben Startzeit und Weg vom Förderband stehen.
local function tragen(player: Player, s: Schicht): boolean
	local character = player.Character
	local brust = character and character:FindFirstChild("UpperTorso")
	if not brust or not brust:IsA("BasePart") then
		return false
	end
	local neu = s.kiste == nil
	local k = s.kiste or neueKiste()
	s.kiste = k
	loesen(k)
	k.Anchored = false
	nurDeko(k)
	kisteHinsetzen(k, brust.CFrame * TRAGE_VERSATZ)
	local weld = Instance.new("Weld")
	weld.Part0 = brust
	weld.Part1 = k
	weld.C0 = TRAGE_VERSATZ
	weld.Parent = k
	k.Parent = character

	s.traegt = true
	s.verloren = false
	if neu then
		s.start = os.clock()
		s.weg = if annahme then (annahme.Position - brust.Position).Magnitude else 0
	end
	Jobs.hinweis(player, "Bring die Gelee-Kiste zur Laderampe " .. zaehler(s))
	zielLaderampe(player)
	Jobs.klang(player, "KisteAuf")
	return true
end

-- Kiste fliegt beim Umplumpsen aus den Ärmchen
local function fallenLassen(player: Player, s: Schicht)
	local k = s.kiste
	if not k or not s.traegt then
		return
	end
	-- Gummi-Körper: Manchmal hält der Glibb die Kiste fest
	local chance = Faehigkeiten.halteChance(player)
	if chance > 0 and math.random() < chance then
		Jobs.meldung(player, "Gummi-Griff hält die Kiste!")
		return
	end

	s.traegt = false
	s.verloren = true
	s.verlorenSeit = os.clock()
	loesen(k)
	k.Parent = welt and welt.Ordner or workspace
	k.Massless = false
	k.CanCollide = true
	k.CanQuery = true
	k.AssemblyLinearVelocity = Vector3.new(math.random(-12, 12), 30, math.random(-12, 12))
	k.AssemblyAngularVelocity = Vector3.new(math.random(-5, 5), math.random(-5, 5), math.random(-5, 5))

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "AufhebenPrompt"
	prompt.ActionText = "Kiste aufheben"
	prompt.ObjectText = "Kisten-Schicht"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	Jobs.besitzerPrompt(prompt, player) -- nur der Besitzer sieht den Prompt
	prompt.Parent = k
	prompt.Triggered:Connect(function(wer)
		if wer ~= player or schichten[player] ~= s or not s.verloren or s.kiste ~= k then
			return
		end
		if not Jobs.lebt(player) or not Jobs.nahGenug(player, k.Position, maxAbstand()) then
			return
		end
		if tragen(player, s) then
			Jobs.meldung(player, "Hepp! Kiste wieder aufgehoben.")
		end
	end)

	Jobs.klang(player, "Plopp")
	Jobs.hinweis(player, "Kiste verloren! Heb sie wieder auf oder hol eine neue am Förderband.")
	Jobs.zielSetzen(player, { pos = k.Position, name = "Deine Kiste", symbol = SYMBOL })
	Jobs.meldung(player, "Plopp! Die Kiste ist dir aus den Ärmchen geflutscht.")
	-- Nach der Landung die Zielmarke auf die Kiste setzen
	task.delay(1.5, function()
		if schichten[player] == s and s.verloren and s.kiste == k and gueltig(k) then
			Jobs.zielSetzen(player, { pos = k.Position, name = "Deine Kiste", symbol = SYMBOL })
		end
	end)
end

-- Kiste ist weg (im Wasser versunken, zu lange liegen geblieben): die Schicht geht weiter
local function kisteVerschwunden(player: Player, s: Schicht, text: string)
	kisteWeg(s)
	Jobs.hinweis(player, "Hol eine neue Kiste am Förderband " .. zaehler(s))
	zielFoerderband(player)
	Jobs.meldung(player, text)
end

-- Abschnitt: Nehmen und Abladen ------------------------------------------------------------------

-- Zu schnell für einen ehrlichen Glibb: nicht still abbrechen, sondern Bescheid sagen
local function zuSchnell(player: Player)
	Jobs.meldung(player, "Hoppla, zu schnell! Kurz verschnaufen und nochmal.")
	Jobs.klang(player, "Nein")
end

-- Prompt "Kiste nehmen" am Förderband
local function nehmen(player: Player, stelle: BasePart)
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, stelle.Position, maxAbstand()) then
		return
	end
	-- Schutz vor Tricks: auch der Rückweg von der Laderampe zum Förderband braucht etwas Zeit
	local t = letzteAbgabe[player]
	if t and ausgabe and annahme then
		local rueckweg = math.max(0, (ausgabe.Position - annahme.Position).Magnitude - PROMPT_REICHWEITE)
		if os.clock() - t < rueckweg / Jobs.tempoFuer(player) then
			zuSchnell(player)
			return
		end
	end
	local s = schichten[player]
	if s and s.traegt then
		Jobs.meldung(player, "Du trägst schon eine Kiste!")
		Jobs.klang(player, "Nein")
		return
	end
	local neu = false
	if s and s.verloren then
		kisteWeg(s) -- die alte Kiste am Boden zählt nicht mehr
		Jobs.meldung(player, "Hier ist eine neue Kiste. Die alte räumen wir weg.")
	elseif not s then
		-- Neue Schicht: ein Job pro Spieler (läuft ein anderer, gibt es zuerst eine Warnung)
		if not Jobs.beginnen(player, ART) then
			return
		end
		s = {
			kiste = nil,
			traegt = false,
			verloren = false,
			verlorenSeit = 0,
			geliefert = 0,
			start = os.clock(),
			weg = 0,
		}
		schichten[player] = s
		neu = true
		Jobs.klang(player, "JobStart")
	end
	local schicht = s :: Schicht
	if not tragen(player, schicht) then
		if neu then
			beenden(player) -- Figur ohne Oberkörper (sollte nicht vorkommen)
		end
		return
	end
	if neu then
		Jobs.meldung(
			player,
			string.format("Kisten-Schicht! Bring %d Gelee-Kisten zur Laderampe. Nicht umfallen!", schichtLaenge())
		)
	end
end

-- Abgeladene Kiste auf die Palette stellen: 2 x 2 Kisten unten, darüber 2, dann von vorne
local PLAETZE = {
	Vector3.new(-0.95, 0, -0.75),
	Vector3.new(0.95, 0, -0.75),
	Vector3.new(-0.95, 0, 0.75),
	Vector3.new(0.95, 0, 0.75),
	Vector3.new(-0.95, 1, 0),
	Vector3.new(0.95, 1, 0),
}
-- Die getragene Kiste selbst wird NICHT umgesetzt, sondern gelöscht und durch eine frische ersetzt:
-- Sie hing bis eben an der Figur, deren Physik der Client rechnet. In Studio blieb sie deshalb dort
-- in der Luft stehen, wo der Glibb sie beim Abladen hielt (vor der Rampenkante, Foto 2026-12-05),
-- obwohl der Server sie auf die Palette gesetzt hatte. Eine neue, verankerte Kiste hat keine solche
-- Vorgeschichte und steht für alle Spieler sofort auf der Palette.
local function aufDenStapel(getragen: BasePart)
	getragen:Destroy()
	local palette = annahme
	if not palette or not palette.Parent then
		return
	end
	stapelZahl += 1
	local platz = PLAETZE[(stapelZahl - 1) % MAX_STAPEL + 1]
	if #stapel >= MAX_STAPEL then
		local alt = table.remove(stapel, 1)
		if alt then
			alt:Destroy()
		end
	end
	-- Fertig hinsetzen, bevor sie in die Welt kommt; Körper und Kleinteile verankert (nichts rutscht)
	local k = neueKiste()
	k.Name = "AbgeladeneKiste"
	k.Anchored = true
	for _, kind in k:GetChildren() do
		if kind:IsA("BasePart") then
			kind.Anchored = true
		end
	end
	kisteHinsetzen(
		k,
		palette.CFrame
			* CFrame.new(platz.X, palette.Size.Y / 2 + KISTE.Y / 2 + platz.Y * KISTE.Y, platz.Z)
			* CFrame.Angles(0, math.rad(math.random(-6, 6)), 0)
	)
	k.Parent = palette.Parent
	table.insert(stapel, k)
end

-- Prompt "Kiste abladen" an der Laderampe
local function abladen(player: Player, stelle: BasePart)
	local s = schichten[player]
	if not s then
		Jobs.meldung(player, "Du hast gerade keine Kiste. Hol dir eine am Förderband!")
		Jobs.klang(player, "Nein")
		return
	end
	if s.verloren then
		Jobs.meldung(player, "Deine Kiste liegt noch irgendwo herum. Heb sie zuerst auf!")
		Jobs.klang(player, "Nein")
		return
	end
	local k = s.kiste
	if not s.traegt or not k then
		Jobs.meldung(player, "Du trägst gerade keine Kiste. Hol dir eine am Förderband!")
		Jobs.klang(player, "Nein")
		return
	end
	-- Schutz vor Tricks: nah genug dran und nicht schneller als ein ehrlicher Glibb laufen kann
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, stelle.Position, maxAbstand()) then
		return
	end
	local minZeit = math.max(zahl(cfg().MinZeit, 1), math.max(0, s.weg - PROMPT_REICHWEITE) / Jobs.tempoFuer(player))
	if os.clock() - s.start < minZeit then
		zuSchnell(player)
		return
	end

	local lohn = math.floor(zahl(cfg().LohnProKiste, 15))
	s.kiste = nil
	s.traegt = false
	s.geliefert += 1
	letzteAbgabe[player] = os.clock()
	aufDenStapel(k)

	if s.geliefert >= schichtLaenge() then
		-- Schicht geschafft
		local bonus = math.floor(zahl(cfg().SchichtBonus, 25))
		PlayerData.addPerlen(player, lohn + bonus)
		Jobs.klang(player, "KisteAb", s.geliefert)
		Jobs.klang(player, "Abgeliefert", lohn + bonus)
		Jobs.klang(player, "Bonus", bonus)
		Jobs.meldung(
			player,
			string.format("Schicht geschafft! +%d Perlen (davon %d Schicht-Bonus)", lohn + bonus, bonus)
		)
		beenden(player)
		-- Andere Module (Gelee-Lieferjob) erfahren von der geschafften Schicht
		for _, fn in beiSchicht do
			task.spawn(fn, player)
		end
		return
	end
	PlayerData.addPerlen(player, lohn)
	Jobs.klang(player, "KisteAb", s.geliefert)
	Jobs.klang(player, "Abgeliefert", lohn)
	Jobs.meldung(player, string.format("Abgeladen! +%d Perlen (%d/%d)", lohn, s.geliefert, schichtLaenge()))
	Jobs.hinweis(player, "Hol die nächste Kiste am Förderband " .. zaehler(s))
	zielFoerderband(player)
end

-- Abschnitt: Stellen finden (das Festland kommt erst nach dem Start) ------------------------------

local function neueAusgabe(stelle: Instance)
	if not stelle:IsA("BasePart") or stelle:FindFirstChild("KistenPrompt") then
		return
	end
	ausgabe = ausgabe or stelle
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "KistenPrompt"
	prompt.ActionText = "Kiste nehmen"
	prompt.ObjectText = "Kisten-Schicht"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = stelle
	prompt.Triggered:Connect(function(player)
		nehmen(player, stelle)
	end)
end

local function neueAnnahme(stelle: Instance)
	if not stelle:IsA("BasePart") or stelle:FindFirstChild("KistenPrompt") then
		return
	end
	annahme = annahme or stelle
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "KistenPrompt"
	prompt.ActionText = "Kiste abladen"
	prompt.ObjectText = "Kisten-Schicht"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	Jobs.jobPrompt(prompt, ART, nil) -- der Client zeigt ihn nur während der Schicht
	prompt.Parent = stelle
	prompt.Triggered:Connect(function(player)
		abladen(player, stelle)
	end)
end

local function beobachte(tag: string, fn: (Instance) -> ())
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(stelle)
		local ok, fehler = pcall(fn, stelle)
		if not ok then
			warn("[KistenJob] " .. tag .. ": " .. tostring(fehler))
		end
	end)
	for _, stelle in CollectionService:GetTagged(tag) do
		local ok, fehler = pcall(fn, stelle)
		if not ok then
			warn("[KistenJob] " .. tag .. ": " .. tostring(fehler))
		end
	end
end

-- Abschnitt: Figur, Verlassen, Aufpassen ---------------------------------------------------------

local function beiFigur(player: Player, character: Model)
	-- Neue Figur (z. B. nach Tod): die Schicht ist vorbei
	if schichten[player] then
		beenden(player)
		Jobs.meldung(player, "Deine Kisten-Schicht wurde abgebrochen.")
	end
	character:GetAttributeChangedSignal("Ragdoll"):Connect(function()
		local s = schichten[player]
		if s and character:GetAttribute("Ragdoll") == true and player.Character == character then
			fallenLassen(player, s)
		end
	end)
end

-- Jede Sekunde: Kisten im Wasser oder zu lange am Boden wegräumen
local function aufpassen()
	local liegezeit = zahl(cfg().Liegezeit, 45)
	for player, s in schichten do
		local k = s.kiste
		if s.verloren and k then
			if k.Parent == nil or k.Position.Y < -2 then
				kisteVerschwunden(player, s, "Blubb, die Kiste ist im Wasser versunken. Hol eine neue am Förderband.")
			elseif os.clock() - s.verlorenSeit > liegezeit then
				kisteVerschwunden(player, s, "Die Kiste ist weg. Hol eine neue am Förderband.")
			end
		elseif s.traegt and k and k.Parent == nil then
			kisteVerschwunden(player, s, "Deine Kiste ist weg. Hol eine neue am Förderband.")
		end
	end
end

-- Abschnitt: Start -------------------------------------------------------------------------------

function KistenJob.init(w, r, Glibb)
	welt = w
	Jobs.init(r)
	-- Bei Jobs.luau anmelden: wechselt der Spieler zu einem anderen Job, wird die Kiste weggeräumt
	Jobs.registrieren(ART, {
		name = "Kisten-Schicht",
		bei = "in der Kisten-Schicht",
		wechsel = "zur Kisten-Schicht",
		abbrechen = function(player: Player)
			beenden(player)
		end,
	})

	beobachte(TAG_AUSGABE, neueAusgabe)
	beobachte(TAG_ANNAHME, neueAnnahme)

	Glibb.beimSpawnen(beiFigur)
	Players.PlayerRemoving:Connect(function(player)
		beenden(player)
		letzteAbgabe[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			local ok, fehler = pcall(aufpassen)
			if not ok then
				warn("[KistenJob] " .. tostring(fehler))
			end
		end
	end)
end

-- Ruft fn(player) auf, sobald ein Spieler eine ganze Kisten-Schicht geschafft hat (LieferJob.luau
-- schaltet damit den Gelee-Lieferjob frei)
function KistenJob.beiSchichtGeschafft(fn: (Player) -> ())
	table.insert(beiSchicht, fn)
end

return KistenJob
