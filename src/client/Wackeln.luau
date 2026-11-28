-- Lässt alle Glibbs wackeln, nur als Optik auf dem eigenen Bildschirm.
--
-- 1. Jede Gelee-Kugel hängt an einer Feder: Bewegt sich der Glibb, hängt das Gelee etwas
--    hinterher und schwingt nach. Dazu kommt ein leichtes "Atmen".
-- 2. Beim harten Landen wird der Körper kurz platt gequetscht und federt zurück.
--    Im schnellen Fall streckt er sich ein wenig in die Länge.
-- Die Teile werden vom Server mit den Tags "GlibbWeld" und "GlibbMesh" markiert.

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local Wackeln = {}

-- Federn für die Position der Gelee-Kugeln
local STEIFHEIT = 140
local DAEMPFUNG = 9
local NACHHAENGEN = 0.022 -- wie weit das Gelee pro Stud/s Geschwindigkeit hinterherhängt
local MAX_VERSATZ = 0.7

-- Federn für das Platt-Quetschen
local QUETSCH_STEIFHEIT = 260
local QUETSCH_DAEMPFUNG = 11

type Feder = { pos: Vector3, vel: Vector3, basis: CFrame, gewicht: number, phase: number }
type Quetsch = { s: number, v: number, basis: Vector3, letzteVy: number }

local federn: { [Weld]: Feder } = {}
local quetscher: { [SpecialMesh]: Quetsch } = {}

local function weldDazu(w: Instance)
	if not w:IsA("Weld") then
		return
	end
	local basis = w:GetAttribute("BasisC0")
	federn[w] = {
		pos = Vector3.zero,
		vel = Vector3.zero,
		basis = if typeof(basis) == "CFrame" then basis else w.C0,
		gewicht = (w:GetAttribute("Gewicht") :: number?) or 1,
		phase = math.random() * math.pi * 2,
	}
end

local function meshDazu(m: Instance)
	if not m:IsA("SpecialMesh") then
		return
	end
	local basis = m:GetAttribute("BasisScale")
	quetscher[m] = {
		s = 0,
		v = 0,
		basis = if typeof(basis) == "Vector3" then basis else m.Scale,
		letzteVy = 0,
	}
end

local function schritt(dt: number)
	dt = math.min(dt, 1 / 30)
	local zeit = os.clock()

	for w, f in federn do
		local haft = w.Part0
		if not haft or not w.Parent then
			continue
		end
		-- Ziel: entgegen der Bewegung, im Koordinatensystem des Körperteils
		local ziel = haft.CFrame:VectorToObjectSpace(-haft.AssemblyLinearVelocity) * (NACHHAENGEN * f.gewicht)
		if ziel.Magnitude > MAX_VERSATZ then
			ziel = ziel.Unit * MAX_VERSATZ
		end
		local kraft = (ziel - f.pos) * STEIFHEIT - f.vel * DAEMPFUNG
		f.vel += kraft * dt
		f.pos += f.vel * dt

		local atmen = math.sin(zeit * 2.2 + f.phase) * 0.04 * f.gewicht
		w.C0 = f.basis * CFrame.new(f.pos + Vector3.new(0, atmen, 0))
	end

	for m, q in quetscher do
		local teil = m.Parent
		if not teil or not teil:IsA("BasePart") then
			continue
		end
		local vy = teil.AssemblyLinearVelocity.Y

		-- Plötzlicher Stopp nach schnellem Fall = Landung
		if q.letzteVy < -25 and vy > q.letzteVy + 20 then
			local staerke = math.clamp(-q.letzteVy / 80, 0.3, 1.2)
			q.v += staerke * 9
		end
		q.letzteVy = vy

		-- Im Fall leicht in die Länge ziehen (negativer Wert = strecken)
		local ruhe = math.clamp(vy / 200, -0.2, 0)
		local kraft = (ruhe - q.s) * QUETSCH_STEIFHEIT - q.v * QUETSCH_DAEMPFUNG
		q.v += kraft * dt
		q.s = math.clamp(q.s + q.v * dt, -0.5, 0.8)

		local s = q.s
		m.Scale = q.basis * Vector3.new(1 + 0.35 * s, 1 - 0.45 * s, 1 + 0.35 * s)
	end
end

function Wackeln.start()
	for _, w in CollectionService:GetTagged("GlibbWeld") do
		weldDazu(w)
	end
	for _, m in CollectionService:GetTagged("GlibbMesh") do
		meshDazu(m)
	end
	CollectionService:GetInstanceAddedSignal("GlibbWeld"):Connect(weldDazu)
	CollectionService:GetInstanceAddedSignal("GlibbMesh"):Connect(meshDazu)
	CollectionService:GetInstanceRemovedSignal("GlibbWeld"):Connect(function(w)
		federn[w :: Weld] = nil
	end)
	CollectionService:GetInstanceRemovedSignal("GlibbMesh"):Connect(function(m)
		quetscher[m :: SpecialMesh] = nil
	end)

	RunService.RenderStepped:Connect(schritt)
end

return Wackeln
