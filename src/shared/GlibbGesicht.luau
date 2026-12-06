--!strict
-- Gesicht eines Glibbs: Maße und Lagen von Augen, Pupillen, Brauen und der Sonnenbrille.
-- Der Server baut damit die Figur (Glibb.luau), der Kleiderschrank zeigt damit die Anprobe
-- eines Gesichts in der Vorschau (KleiderschrankUi.luau). Beide rechnen so dasselbe.
--
-- Maße in H (Figurgröße), u/v auf der Kopf-Hülle (-1 .. 1, Anteil der halben Breite/Höhe).

local GlibbGesicht = {}

GlibbGesicht.MASSE = {
	-- Augäpfel: weiß, leicht oval, ragen etwas aus der Oberfläche
	Auge = { u = 0.34, v = 0.32, groesse = Vector3.new(0.165, 0.195, 0.11), raus = -0.012, gewicht = 0.25 },
	-- Pupille auf dem Augapfel (u, v relativ zum Augapfel; u > 0 = zur Nase hin)
	Pupille = { u = 0.1, v = -0.06, groesse = Vector3.new(0.105, 0.13, 0.05), raus = -0.008 },
	-- Glanzpunkt auf der Pupille (u, v relativ zur Pupille, nicht gespiegelt: Licht von einer Seite)
	Augenglanz = { u = -0.4, v = 0.42, groesse = Vector3.new(0.034, 0.034, 0.02), raus = -0.004 },
	-- Brauen: kleine dunkle Bögen über den Augen. drehung in Grad, + = äußeres Ende höher.
	-- neigung < 0 kippt die Unterkante in den Kopf, so dass nur ein Bogen herausschaut.
	Braue = {
		u = 0.33,
		v = 0.74,
		groesse = Vector3.new(0.125, 0.06, 0.03),
		raus = -0.008,
		drehung = -6,
		neigung = -45,
	},
	-- Mund: dunkles Oval, oben in den Kopf gekippt (neigung in Grad), so dass nur die untere
	-- Hälfte herausschaut: ein offenes Lächeln. Der Client macht daraus beim Erschrecken ein "O".
	Mund = { u = 0, v = -0.1, groesse = Vector3.new(0.13, 0.085, 0.03), raus = -0.012, neigung = 40 },
	-- Bäckchen: rosa, flach, halb durchsichtig
	Baeckchen = { u = 0.6, v = -0.07, groesse = Vector3.new(0.12, 0.07, 0.025), raus = -0.004, transparenz = 0.3 },
	-- Sonnenbrille des coolen Gesichts: dunkle Gläser vor den Augen und ein Steg dazwischen
	Glas = { u = 0.34, v = 0.33, groesse = Vector3.new(0.2, 0.17, 0.035), raus = 0.04 },
	Steg = { u = 0, v = 0.38, groesse = Vector3.new(0.07, 0.03, 0.025), raus = 0.035 },
	BrilleFarbe = Color3.fromRGB(28, 28, 44),
}

-- Gesichter aus dem Kleiderschrank, je Seite (1 = links, 2 = rechts):
-- auge = Anteil der normalen Augenhöhe, braueV = Höhe der Braue, braueDrehung in Grad.
export type Art = { auge: { number }, braueV: { number }, braueDrehung: { number }, brille: boolean? }
GlibbGesicht.ARTEN = {
	normal = { auge = { 1, 1 }, braueV = { 0.74, 0.74 }, braueDrehung = { -6, -6 } },
	-- 😎 Sonnenbrille, Augen halb zu, gerade Brauen
	cool = { auge = { 0.6, 0.6 }, braueV = { 0.66, 0.66 }, braueDrehung = { 4, 4 }, brille = true },
	-- 😜 ein Auge zugekniffen, die andere Braue hochgezogen
	frech = { auge = { 0.28, 1 }, braueV = { 0.68, 0.84 }, braueDrehung = { 6, 22 } },
} :: { [string]: Art }

function GlibbGesicht.art(gesicht: string?): Art
	return GlibbGesicht.ARTEN[gesicht or "normal"] or GlibbGesicht.ARTEN.normal
end

-- Punkt auf der Vorderseite (-Z) eines Ellipsoids mit den Halbachsen ha (in Studs).
-- Ellipsoid-Gleichung: (x/a)² + (y/b)² + (z/c)² = 1  =>  z = -c · sqrt(1 - u² - v²)
-- mit x = u·a, y = v·b. Die Flächennormale ist (x/a², y/b², z/c²).
-- Rückgabe: CFrame im Raum des Ellipsoids, um raus (Studs) entlang der Normale verschoben,
-- LookVector = Normale nach außen. drehungGrad dreht das Teil um die Normale, neigungGrad kippt
-- die Oberkante des Teils in die Fläche hinein (Drehung um die lokale X-Achse).
function GlibbGesicht.aufOberflaeche(
	ha: Vector3,
	u: number,
	v: number,
	raus: number,
	drehungGrad: number?,
	neigungGrad: number?
): CFrame
	local summe = u * u + v * v
	if summe > 0.99 then
		-- Punkt läge neben dem Ellipsoid: auf den Rand zurückziehen
		local f = math.sqrt(0.99 / summe)
		u *= f
		v *= f
		summe = 0.99
	end
	local x = u * ha.X
	local y = v * ha.Y
	local z = -ha.Z * math.sqrt(1 - summe)
	local normale = Vector3.new(x / (ha.X * ha.X), y / (ha.Y * ha.Y), z / (ha.Z * ha.Z)).Unit
	local p = Vector3.new(x, y, z) + normale * raus
	local cf = CFrame.lookAt(p, p + normale)
	if drehungGrad and drehungGrad ~= 0 then
		cf *= CFrame.Angles(0, 0, math.rad(drehungGrad))
	end
	if neigungGrad and neigungGrad ~= 0 then
		cf *= CFrame.Angles(math.rad(neigungGrad), 0, 0)
	end
	return cf
end

export type Lage = { cf: CFrame, groesse: Vector3 }
export type Seite = {
	seite: number,
	auge: Lage, -- im Raum der Kopf-Hülle
	pupille: Lage, -- im Raum des Augapfels
	glanz: Lage, -- im Raum der Pupille
	braue: Lage, -- im Raum der Kopf-Hülle
}

-- Lagen der Augen-Teile und Brauen beider Seiten. ha = Halbachsen der Kopf-Hülle in Studs.
function GlibbGesicht.augen(ha: Vector3, H: number, gesicht: string?): { Seite }
	local G = GlibbGesicht.MASSE
	local art = GlibbGesicht.art(gesicht)
	local liste = {}
	for i, seite in { -1, 1 } do
		local A = G.Auge
		local augeGroesse = Vector3.new(A.groesse.X, A.groesse.Y * art.auge[i], A.groesse.Z)
		local P = G.Pupille
		local pupilleGroesse = P.groesse
		if augeGroesse.Y < A.groesse.Y then
			pupilleGroesse = Vector3.new(P.groesse.X, math.min(P.groesse.Y, augeGroesse.Y * 0.75), P.groesse.Z)
		end
		local L = G.Augenglanz
		local B = G.Braue
		table.insert(liste, {
			seite = seite,
			auge = { cf = GlibbGesicht.aufOberflaeche(ha, seite * A.u, A.v, A.raus * H), groesse = augeGroesse * H },
			pupille = {
				cf = GlibbGesicht.aufOberflaeche(augeGroesse * (H / 2), -seite * P.u, P.v, P.raus * H),
				groesse = pupilleGroesse * H,
			},
			glanz = {
				cf = GlibbGesicht.aufOberflaeche(pupilleGroesse * (H / 2), L.u, L.v, L.raus * H),
				groesse = L.groesse * H,
			},
			braue = {
				cf = GlibbGesicht.aufOberflaeche(
					ha,
					seite * B.u,
					art.braueV[i],
					B.raus * H,
					seite * art.braueDrehung[i],
					B.neigung
				),
				groesse = B.groesse * H,
			},
		})
	end
	return liste
end

-- Teile der Sonnenbrille (im Raum der Kopf-Hülle), leer ohne Brille
function GlibbGesicht.brille(ha: Vector3, H: number, gesicht: string?): { Lage }
	if not GlibbGesicht.art(gesicht).brille then
		return {}
	end
	local G = GlibbGesicht.MASSE
	local teile = {}
	for _, seite in { -1, 1 } do
		table.insert(teile, {
			cf = GlibbGesicht.aufOberflaeche(ha, seite * G.Glas.u, G.Glas.v, G.Glas.raus * H),
			groesse = G.Glas.groesse * H,
		})
	end
	table.insert(teile, {
		cf = GlibbGesicht.aufOberflaeche(ha, 0, G.Steg.v, G.Steg.raus * H),
		groesse = G.Steg.groesse * H,
	})
	return teile
end

return GlibbGesicht
