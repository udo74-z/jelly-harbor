-- Verwandelt jeden Spieler in einen Glibb: einen halbdurchsichtigen Wackelpudding-Tropfen.
--
-- Unter der Hülle steckt die normale R15-Figur von Roblox. Kopf und Rumpf werden unsichtbar,
-- darüber kommen drei Gelee-Kugeln, Glubschaugen und Luftblasen. Arme und Beine bleiben
-- sichtbar und werden zu Gelee-Tentakeln und Stummelfüßen.
-- Das Wackeln selbst passiert auf dem Client (src/client/Wackeln.luau), anhand der Tags
-- "GlibbWeld" und "GlibbMesh", die hier gesetzt werden.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Glibb = {}

local beimSpawnenListe: { (Player, Model) -> () } = {}

local function beschreibung(): HumanoidDescription
	local d = Instance.new("HumanoidDescription")
	local farbe = Config.Farben.Glibb
	d.HeadColor = farbe
	d.TorsoColor = farbe
	d.LeftArmColor = farbe
	d.RightArmColor = farbe
	d.LeftLegColor = farbe
	d.RightLegColor = farbe
	d.HeightScale = 0.9
	d.BodyTypeScale = 0
	d.ProportionScale = 0
	return d
end

-- Eine Gelee-Kugel, die per Weld an einem Körperteil hängt.
-- gewicht: wie stark sie nachwackelt (1 = normal)
local function gelee(
	name: string,
	groesse: Vector3,
	haftTeil: BasePart,
	versatz: CFrame,
	props,
	parent: Instance,
	gewicht: number
)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(1, 1, 1)
	p.Color = props.Color or Config.Farben.Glibb
	p.Material = props.Material or Enum.Material.Glass
	p.Transparency = props.Transparency or 0
	p.Reflectance = props.Reflectance or 0
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CFrame = haftTeil.CFrame * versatz

	-- Die Kugelform kommt vom Mesh, damit sie sich beim Landen platt quetschen lässt
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = groesse
	mesh:SetAttribute("BasisScale", groesse)
	CollectionService:AddTag(mesh, "GlibbMesh")
	mesh.Parent = p

	local weld = Instance.new("Weld")
	weld.Part0 = haftTeil
	weld.Part1 = p
	weld.C0 = versatz
	weld:SetAttribute("BasisC0", versatz)
	weld:SetAttribute("Gewicht", gewicht)
	CollectionService:AddTag(weld, "GlibbWeld")
	weld.Parent = p

	p.Parent = parent
	return p
end

local function verwandle(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	local unten = character:WaitForChild("LowerTorso", 5) :: BasePart?
	local oben = character:WaitForChild("UpperTorso", 5) :: BasePart?
	local kopf = character:WaitForChild("Head", 5) :: BasePart?
	if not (humanoid and unten and oben and kopf) then
		warn("[Glibb] Figur ist kein R15-Rig. Bitte in den Spieleinstellungen unter Avatar R15 einstellen.")
		return
	end

	-- Rumpf und Kopf verschwinden unter der Gelee-Hülle
	for _, teil in { unten, oben, kopf } do
		teil.Transparency = 1
	end
	local gesicht = kopf:FindFirstChildOfClass("Decal")
	if gesicht then
		gesicht:Destroy()
	end

	-- Arme und Beine werden zu Gelee
	for _, d in character:GetChildren() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" and d ~= unten and d ~= oben and d ~= kopf then
			d.Material = Enum.Material.Glass
			d.Color = Config.Farben.Glibb
			d.Transparency = 0.2
		end
	end

	local huelle = Instance.new("Folder")
	huelle.Name = "GlibbKoerper"
	huelle.Parent = character

	local gel = { Color = Config.Farben.Glibb, Transparency = 0.3, Reflectance = 0.08 }

	-- Tropfenform: unten breit, oben schmal
	gelee("Bauch", Vector3.new(4.4, 4.0, 4.0), unten, CFrame.new(0, 0.3, 0), gel, huelle, 1.0)
	gelee("Brust", Vector3.new(3.6, 3.4, 3.4), oben, CFrame.new(0, 0.2, 0), gel, huelle, 0.8)
	gelee("Spitze", Vector3.new(2.8, 3.0, 2.8), kopf, CFrame.new(0, 0.2, 0), gel, huelle, 1.3)

	-- Glubschaugen, die etwas mehr schwimmen als der Rest
	local weiss = { Color = Config.Farben.Auge, Material = Enum.Material.SmoothPlastic }
	local schwarz = { Color = Config.Farben.Pupille, Material = Enum.Material.SmoothPlastic }
	for _, x in { -0.45, 0.45 } do
		gelee("Auge", Vector3.new(0.9, 0.9, 0.9), kopf, CFrame.new(x, 0.3, -1.15), weiss, huelle, 1.6)
		gelee("Pupille", Vector3.new(0.45, 0.45, 0.45), kopf, CFrame.new(x, 0.3, -1.55), schwarz, huelle, 1.6)
	end

	-- Luftblasen im Bauch
	local blase = { Color = Config.Farben.Blase, Transparency = 0.45, Material = Enum.Material.SmoothPlastic }
	gelee("Blase", Vector3.new(0.5, 0.5, 0.5), unten, CFrame.new(0.9, 0.6, -0.8), blase, huelle, 0.5)
	gelee("Blase", Vector3.new(0.35, 0.35, 0.35), unten, CFrame.new(-0.7, -0.2, -0.9), blase, huelle, 0.6)
	gelee("Blase", Vector3.new(0.4, 0.4, 0.4), oben, CFrame.new(0.5, 0.5, -0.9), blase, huelle, 0.5)
end

local function spawne(player: Player)
	if not player.Parent then
		return
	end
	local ok, fehler = pcall(function()
		player:LoadCharacterWithHumanoidDescription(beschreibung())
	end)
	if not ok then
		warn("[Glibb] Figur mit Beschreibung laden fehlgeschlagen: " .. tostring(fehler))
		player:LoadCharacter()
	end
end

local function beiFigur(player: Player, character: Model)
	verwandle(character)

	for _, fn in beimSpawnenListe do
		task.spawn(fn, player, character)
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.Died:Connect(function()
			task.delay(Players.RespawnTime, function()
				if player.Character == character then
					spawne(player)
				end
			end)
		end)
	end
end

local function spielerDazu(player: Player)
	player.CharacterAdded:Connect(function(character)
		beiFigur(player, character)
	end)
	task.spawn(spawne, player)
end

-- Registriert eine Funktion, die bei jedem (Neu-)Spawn eines Glibbs aufgerufen wird
function Glibb.beimSpawnen(fn: (Player, Model) -> ())
	table.insert(beimSpawnenListe, fn)
end

function Glibb.init()
	-- Wir laden die Figuren selbst, damit jeder Glibb gleich aussieht
	Players.CharacterAutoLoads = false
	Players.PlayerAdded:Connect(spielerDazu)
	for _, player in Players:GetPlayers() do
		spielerDazu(player)
	end
end

return Glibb
