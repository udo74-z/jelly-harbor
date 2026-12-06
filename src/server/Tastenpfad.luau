-- Tasten-Parcours im Baumhausdorf (Runde 6): ein Geschicklichkeitsspiel über die Baumhausbrücken.
--
-- Ablauf: Am Ahornhaus die Start-Taste drücken (Prompt "Starten"). Dann über die Brücke zum Buchenhaus, auf
-- schwebenden Tasten (J E L L Y) hinüber zum Teichblick, über die Brücken zum Eichenhaus und zum Moosnest und
-- dort auf Tasten (H A R B O R) hinauf zur Leertaste (Ziel). Jede Taste klickt wie eine Tastatur (das spielt
-- nur der eigene Bildschirm, src/client/Tastenpfad.luau). Wer herunterfällt, beginnt am letzten erreichten
-- Baumhaus wieder (Kontrollpunkte). Im Ziel gibt es Perlen (Config.Tasten), schnell gibt es mehr.
--
-- Die Tasten, Start und Ziel baut Zonen/Wackelwald.luau (Tags TastenTaste, TastenStart, TastenZiel); die
-- Lage der Baumhäuser und die Reihenfolge kommen aus Wackelwald.plan(). Dieser Server prüft 10-mal je Sekunde
-- nur die Spieler, die gerade laufen: Kontrollpunkt erreicht, abgestürzt, im Ziel, zu lange unterwegs.
--
-- Spieler-Attribute für den Client: TastenStart (Serverzeit beim Start, nil = läuft nicht),
-- TastenBestzeit (beste Zeit in diesem Besuch, Sekunden).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)

local Tastenpfad = {}

local TAG_START = "TastenStart"
local TAG_ZIEL = "TastenZiel"
local PLATTFORM_R = 9 -- Radius einer Baumhaus-Plattform (Wackelwald.luau)
local TAKT = 0.1 -- Sekunden zwischen zwei Prüfungen

type Lauf = {
	start: number, -- os.clock() beim Start
	naechster: number, -- Index in plan.tasten.reihe: dieses Baumhaus kommt als Nächstes
	zuletzt: number, -- Baum-Nummer des letzten erreichten Baumhauses (Neustart nach einem Sturz)
	stuerze: number,
	fertig: boolean,
}

local laeufe: { [Player]: Lauf } = {}
local plan = nil -- Wackelwald.plan()
local ziel: BasePart? = nil
local tiefstesDeck = math.huge
local mitteDorf = Vector3.zero

local function wert(name: string, standard: number): number
	local c = Config.Tasten
	local w = if type(c) == "table" then c[name] else nil
	return if type(w) == "number" then w else standard
end

local function wurzelVon(player: Player): BasePart?
	local character = player.Character
	local w = character and character:FindFirstChild("HumanoidRootPart")
	return if w and w:IsA("BasePart") then w else nil
end

local function zeitText(s: number): string
	local text = string.format("%.1f", s)
	return (string.gsub(text, "%.", ","))
end

local function beenden(player: Player, meldung: string?)
	laeufe[player] = nil
	if player.Parent then
		player:SetAttribute("TastenStart", nil)
		if meldung then
			Jobs.meldung(player, meldung)
		end
	end
end

-- Zurück auf das Baumhaus nr (nach einem Sturz oder im Ziel): auf die Plattform, Blick zum nächsten Baumhaus
local function aufsBaumhaus(player: Player, nr: number, blickNr: number?)
	local w = wurzelVon(player)
	local b = plan and plan.baeume[nr]
	if not w or not b then
		return
	end
	local blick = if blickNr and plan.baeume[blickNr] then plan.baeume[blickNr].mitte else b.mitte + Vector3.xAxis
	local richtung = Vector3.new(blick.X - b.mitte.X, 0, blick.Z - b.mitte.Z)
	richtung = if richtung.Magnitude > 0.1 then richtung.Unit else Vector3.xAxis
	local p = b.mitte + richtung * (PLATTFORM_R - 2.2) + Vector3.new(0, b.deck + 3.5, 0)
	w.AssemblyLinearVelocity = Vector3.zero
	local character = player.Character
	if character then
		character:PivotTo(CFrame.lookAt(p, p + richtung))
	end
end

local function imZiel(pos: Vector3): boolean
	local z = ziel
	if not z or not z.Parent then
		return false
	end
	local lokal = z.CFrame:PointToObjectSpace(pos)
	return math.abs(lokal.X) <= z.Size.X / 2 + 0.5
		and math.abs(lokal.Z) <= z.Size.Z / 2 + 0.5
		and lokal.Y > 0
		and lokal.Y < z.Size.Y / 2 + 6
end

local function geschafft(player: Player, l: Lauf)
	l.fertig = true
	local zeit = os.clock() - l.start
	if zeit < wert("MinZeit", 20) then
		Jobs.klang(player, "Nein")
		beenden(player, "Hoppla, das ging zu schnell. Lauf den Parcours noch einmal ehrlich!")
		return
	end
	local lohn = math.max(0, math.floor(wert("Lohn", 40)))
	local schnell = zeit < wert("SchnellUnter", 75)
	if schnell then
		lohn += math.max(0, math.floor(wert("SchnellBonus", 20)))
	end
	PlayerData.addPerlen(player, lohn)
	local alt = player:GetAttribute("TastenBestzeit")
	local neu = type(alt) ~= "number" or zeit < alt
	if neu then
		player:SetAttribute("TastenBestzeit", zeit)
	end
	Jobs.klang(player, "Bonus", lohn)
	local text = string.format("Geschafft in %s s! +%d Perlen", zeitText(zeit), lohn)
	if schnell then
		text ..= " (mit Flink-Bonus)"
	end
	if neu then
		text ..= ". Neue Bestzeit!"
	elseif type(alt) == "number" then
		text ..= string.format(". Deine Bestzeit: %s s", zeitText(alt))
	end
	beenden(player, text)
	-- nach einem Moment zurück aufs Moosnest (der Sprung von der Leertaste wäre sehr tief)
	local letzter = plan.tasten.reihe[#plan.tasten.reihe]
	task.delay(2.5, function()
		if laeufe[player] == nil and player.Parent and Jobs.lebt(player) then
			local w = wurzelVon(player)
			if w and imZiel(w.Position) then
				aufsBaumhaus(player, letzter, nil)
			end
		end
	end)
end

local function pruefe(player: Player, l: Lauf)
	local w = wurzelVon(player)
	if not w or not Jobs.lebt(player) then
		beenden(player, nil)
		return
	end
	local pos = w.Position
	local reihe = plan.tasten.reihe
	-- Kontrollpunkt: das nächste Baumhaus erreicht (auf der Plattform)
	local nr = reihe[l.naechster]
	local b = nr and plan.baeume[nr]
	if b then
		local flach = Vector3.new(pos.X - b.mitte.X, 0, pos.Z - b.mitte.Z).Magnitude
		if flach <= PLATTFORM_R and pos.Y > b.deck - 1 and pos.Y < b.deck + 8 then
			l.zuletzt = nr
			l.naechster += 1
			Jobs.klang(player, "Plopp")
			Jobs.meldung(player, string.format("%s geschafft! (%d von %d)", b.name, l.naechster - 2, #reihe - 1))
		end
	end
	-- Ziel (erst nach allen Baumhäusern)
	if l.naechster > #reihe and imZiel(pos) then
		geschafft(player, l)
		return
	end
	-- Abgestürzt: zurück zum letzten Baumhaus
	if pos.Y < tiefstesDeck - wert("Absturz", 7) then
		l.stuerze += 1
		local naechstes = reihe[math.min(l.naechster, #reihe)]
		aufsBaumhaus(player, l.zuletzt, naechstes)
		Jobs.klang(player, "Nein")
		Jobs.meldung(player, "Runtergefallen! Weiter geht's am " .. plan.baeume[l.zuletzt].name .. ".")
		return
	end
	-- zu lange oder zu weit weg: der Lauf endet
	if os.clock() - l.start > wert("MaxZeit", 300) then
		beenden(player, "Die Zeit für den Tasten-Parcours ist um. Versuch es gleich noch einmal!")
	elseif Vector3.new(pos.X - mitteDorf.X, 0, pos.Z - mitteDorf.Z).Magnitude > 160 then
		beenden(player, "Du hast den Tasten-Parcours verlassen.")
	end
end

local function starten(player: Player, stelle: BasePart)
	if laeufe[player] or not plan then
		return
	end
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, stelle.Position, 10) then
		return
	end
	local reihe = plan.tasten.reihe
	laeufe[player] = { start = os.clock(), naechster = 2, zuletzt = reihe[1], stuerze = 0, fertig = false }
	player:SetAttribute("TastenStart", Workspace:GetServerTimeNow())
	Jobs.klang(player, "JobStart")
	Jobs.meldung(
		player,
		"Los! Über die Brücken und die Tasten bis zur Leertaste. Wer runterfällt, macht am letzten Baumhaus weiter."
	)
end

local function neueStart(inst: Instance)
	if not inst:IsA("BasePart") or inst:FindFirstChild("TastenPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TastenPrompt"
	prompt.ActionText = "Starten"
	prompt.ObjectText = "Tasten-Parcours"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = inst
	prompt.Triggered:Connect(function(player)
		starten(player, inst)
	end)
end

local function beobachte(tag: string, fn: (Instance) -> ())
	CollectionService:GetInstanceAddedSignal(tag):Connect(fn)
	for _, inst in CollectionService:GetTagged(tag) do
		task.spawn(fn, inst)
	end
end

function Tastenpfad.init(remotes)
	Jobs.init(remotes)
	local ok, Wackelwald = pcall(require, (script.Parent :: any).Zonen.Wackelwald)
	if not ok then
		warn("[Tastenpfad] Wackelwald fehlt: " .. tostring(Wackelwald))
		return
	end
	local okPlan, p = pcall(Wackelwald.plan)
	if not okPlan or type(p) ~= "table" or not p.tasten then
		warn("[Tastenpfad] kein Plan: " .. tostring(p))
		return
	end
	plan = p
	local summe = Vector3.zero
	for _, b in p.baeume do
		tiefstesDeck = math.min(tiefstesDeck, b.deck)
		summe += b.mitte
	end
	mitteDorf = summe / math.max(1, #p.baeume)

	beobachte(TAG_START, neueStart)
	beobachte(TAG_ZIEL, function(inst)
		if inst:IsA("BasePart") then
			ziel = inst
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		laeufe[player] = nil
	end)
	Players.PlayerAdded:Connect(function(player)
		player.CharacterAdded:Connect(function()
			if laeufe[player] then
				beenden(player, nil)
			end
		end)
	end)
	for _, player in Players:GetPlayers() do
		player.CharacterAdded:Connect(function()
			if laeufe[player] then
				beenden(player, nil)
			end
		end)
	end
	task.spawn(function()
		while true do
			task.wait(TAKT)
			for player, l in laeufe do
				if not l.fertig then
					local okP, fehler = pcall(pruefe, player, l)
					if not okP then
						warn("[Tastenpfad] " .. tostring(fehler))
						beenden(player, nil)
					end
				end
			end
		end
	end)
end

-- Nur für Tests in Studio: laufende Läufe (Kopien)
function Tastenpfad._test(): { [string]: any }
	local kopie = {}
	for player, l in laeufe do
		kopie[player] = table.clone(l)
	end
	return { laeufe = kopie, plan = plan }
end

return Tastenpfad
