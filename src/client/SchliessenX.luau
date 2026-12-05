--!strict
-- Das X in Schließen-Knöpfen, für alle Fenster gleich.
--
-- Warum kein Schrift-Zeichen: Die Spiel-Schrift FredokaOne hat kein "✕". Roblox zeigt dann gar
-- nichts, der Knopf blieb ein leerer Punkt (Foto "Meine Autos", 2026-12-05). Darum wird das X aus
-- zwei gedrehten Balken gezeichnet: Es sieht in jeder Schrift und auf jedem Gerät gleich aus.
--
-- Neues Fenster mit Schließen-Knopf: SchliessenX.zeichne(knopf, { groesse = ... }) aufrufen.
-- Der Knopf behält seine Fläche und sein Activated, nur sein Text wird geleert.

local SchliessenX = {}

export type Optionen = {
	groesse: number?, -- Breite und Höhe des X in Pixeln (Standard: 45 % der Knopfhöhe, mindestens 12)
	dicke: number?, -- Balkendicke in Pixeln (Standard: ein Fünftel der Größe, mindestens 2,5)
	farbe: Color3?, -- Standard: weiß
	rand: Color3?, -- dunkler Saum, damit das X auch auf hellen Knöpfen sichtbar bleibt
	randSichtbarkeit: number?, -- 0 = voll, 1 = kein Saum (Standard 0,55 wie der Text-Saum der Knöpfe)
}

local WEISS = Color3.fromRGB(255, 255, 255)
local TINTE = Color3.fromRGB(52, 58, 92)

-- Zeichnet ein X mittig in knopf (TextButton oder TextLabel) und gibt die Halterung zurück.
-- Ruft man es zweimal auf, wird das alte X ersetzt.
function SchliessenX.zeichne(knopf: GuiObject, optionen: Optionen?): Frame
	local o: Optionen = optionen or {}
	local groesse = o.groesse
	if not groesse then
		local h = knopf.Size.Y.Offset
		groesse = math.max(12, math.floor(h * 0.45))
	end
	local g: number = groesse :: number
	local dicke = o.dicke or math.max(2.5, g / 5)
	local farbe = o.farbe or WEISS
	local rand = o.rand or TINTE
	local randSicht = o.randSichtbarkeit or 0.55

	local alt = knopf:FindFirstChild("SchliessenX")
	if alt then
		alt:Destroy()
	end
	if knopf:IsA("TextButton") or knopf:IsA("TextLabel") then
		(knopf :: any).Text = ""
	end

	local halter = Instance.new("Frame")
	halter.Name = "SchliessenX"
	halter.AnchorPoint = Vector2.new(0.5, 0.5)
	halter.Position = UDim2.fromScale(0.5, 0.5)
	halter.Size = UDim2.fromOffset(g, g)
	halter.BackgroundTransparency = 1
	halter.BorderSizePixel = 0
	halter.Active = false
	halter.ZIndex = knopf.ZIndex + 1

	-- Balkenlänge: Diagonale des Quadrats, etwas gekürzt (runde Enden). Erst der dunkle Saum
	-- (zwei etwas größere Balken dahinter), dann die hellen Balken darüber: So liegt keine
	-- Saum-Linie quer über der Kreuzung.
	local laenge = math.floor(g * 1.25 + 0.5)
	local function balken(name: string, winkel: number, b: number, d: number, f: Color3, t: number, z: number)
		local teil = Instance.new("Frame")
		teil.Name = name
		teil.AnchorPoint = Vector2.new(0.5, 0.5)
		teil.Position = UDim2.fromScale(0.5, 0.5)
		teil.Size = UDim2.fromOffset(b, d)
		teil.Rotation = winkel
		teil.BackgroundColor3 = f
		teil.BackgroundTransparency = t
		teil.BorderSizePixel = 0
		teil.Active = false
		teil.ZIndex = z
		local ecke = Instance.new("UICorner")
		ecke.CornerRadius = UDim.new(1, 0)
		ecke.Parent = teil
		teil.Parent = halter
	end
	if randSicht < 1 then
		balken("Saum1", 45, laenge + 2, dicke + 2, rand, randSicht, knopf.ZIndex + 1)
		balken("Saum2", -45, laenge + 2, dicke + 2, rand, randSicht, knopf.ZIndex + 1)
	end
	balken("Balken1", 45, laenge, dicke, farbe, 0, knopf.ZIndex + 2)
	balken("Balken2", -45, laenge, dicke, farbe, 0, knopf.ZIndex + 2)

	halter.Parent = knopf
	return halter
end

return SchliessenX
