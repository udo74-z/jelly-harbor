-- Gelee-Laternen (Look-Runde, Stil "Bonbon-Hafen" mit Laternen aus "Gelee-Glanz"):
-- Der Lampenkopf wird ein durchscheinender Gelee-Tropfen in Bonbonfarbe. Tagsüber Glas, nachts macht
-- die Atmosphäre ihn zu Neon (Nachtlicht-Tag) und schaltet das Licht ein, das hier die Farbe des
-- Tropfens bekommt (mit warmem Weiß gemischt, damit Straßen nicht bunt ausgeleuchtet werden).
--
-- Benutzt von Strassen.luau, WorldBuilder.luau und Zonen/Wackelhausen.luau.

local GeleeLaterne = {}

GeleeLaterne.FARBEN = {
	Color3.fromRGB(255, 61, 127), -- Himbeere
	Color3.fromRGB(46, 196, 255), -- Blaubeere
	Color3.fromRGB(255, 184, 0), -- Zitrone
	Color3.fromRGB(33, 212, 138), -- Minze
	Color3.fromRGB(155, 92, 255), -- Traube
}
GeleeLaterne.MAST = Color3.fromRGB(250, 248, 244) -- weißer Mast
GeleeLaterne.DURCHSICHT = 0.2

local WARM = Color3.fromRGB(255, 214, 150)
local LICHT_MISCHUNG = 0.55

-- Feste Farbe je Ort (gleiche Laterne, gleiche Farbe bei jedem Start)
function GeleeLaterne.farbe(pos: Vector3): Color3
	local n = math.floor(pos.X / 7) + math.floor(pos.Z / 7) * 3
	return GeleeLaterne.FARBEN[n % #GeleeLaterne.FARBEN + 1]
end

-- Macht aus einem Lampenkopf (Kugel oder Block) einen Gelee-Tropfen: etwas höher als breit.
-- Ein Licht darin bekommt die passende Farbe. Gibt die Farbe zurück (für Zierteile).
function GeleeLaterne.kopf(p: BasePart): Color3
	local farbe = GeleeLaterne.farbe(p.Position)
	local d = p.Size.X
	if p:IsA("Part") then
		p.Shape = Enum.PartType.Block
	end
	p.Size = Vector3.new(d, d * 1.18, d)
	if not p:FindFirstChildOfClass("SpecialMesh") then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	end
	p.Color = farbe
	p.Material = Enum.Material.Glass
	p.Transparency = GeleeLaterne.DURCHSICHT
	p.CastShadow = false
	GeleeLaterne.lichtFarbe(p)
	return farbe
end

-- Lichter im Kopf auf die Gelee-Farbe stellen (auch für später eingesetzte Lichter aufrufen)
function GeleeLaterne.lichtFarbe(p: BasePart)
	for _, l in p:GetChildren() do
		if l:IsA("PointLight") then
			l.Color = WARM:Lerp(p.Color, LICHT_MISCHUNG)
		end
	end
end

return GeleeLaterne
