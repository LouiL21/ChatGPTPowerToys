--!strict
--[[
	WorldBuilder
	Generates the island the moment the server starts: the central Hub (spawn,
	Arena, leaderboard pillars) and the ring of plot foundations around it.

	Everything is procedural so the repo needs no binary assets and the layout
	stays a config edit. Individual plot contents are built by PlotBuilder when a
	plot is claimed.
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlotConfig = require(ReplicatedStorage.Shared.Config.PlotConfig)
local Build = require(script.Parent.Build)

local WorldBuilder = {}

--[[
	Plot i (1-based) sits on a ring around the hub.

	Orientation matters more than it looks. Roblox's LookVector is a CFrame's
	-Z, so `lookAt(position, hub)` points a plot's -Z at the centre — which put
	the plot's BACK against the path players arrive on. The result was a
	decorative wall across the entrance and the buy-pads stranded at the far
	edge, 150 studs behind the altar.

	Looking outward instead puts +Z toward the hub, which is the direction
	PlotConfig's offsets were written for: pads and the nameplate greet you, the
	altar and buildings sit at the back, and the walls fence the three OUTER
	edges.
]]
function WorldBuilder.plotCFrame(index: number): CFrame
	local angle = (index - 1) / PlotConfig.PLOT_COUNT * math.pi * 2
	local position = Vector3.new(
		math.cos(angle) * PlotConfig.PLOT_RING_RADIUS,
		PlotConfig.GROUND_Y,
		math.sin(angle) * PlotConfig.PLOT_RING_RADIUS
	)
	local hub = Vector3.new(0, PlotConfig.GROUND_Y, 0)
	return CFrame.lookAt(position, position + (position - hub))
end

--[[
	Sky and exposure.

	The first pass ran a bright midday sky at Brightness 2.4 with heavy bloom.
	That is the worst possible backdrop for this game: every neon crystal, node
	and buy-pad blew out to a flat white square, so the world lost all its
	detail and the interface had to fight the background for attention.

	The fix is to light the world for its own content — a deep violet twilight
	that neon reads against, with the exposure pulled well back. Ambient does the
	heavy lifting instead of sun brightness, so nothing is actually hard to see;
	it is just no longer overexposed.
]]
local function buildSky()
	Lighting.Ambient = Color3.fromRGB(104, 96, 136)
	Lighting.OutdoorAmbient = Color3.fromRGB(142, 132, 180)
	Lighting.Brightness = 1.7
	Lighting.ExposureCompensation = -0.05
	-- Half an hour earlier: the sun is still low enough for the violet-and-amber
	-- band, but above the horizon rather than sitting on it. Most of the extra
	-- light comes from ambient and a thinner atmosphere, not from turning the
	-- sun up, so the neon keeps its contrast instead of washing out again.
	Lighting.ClockTime = 18.9
	Lighting.GeographicLatitude = 12
	Lighting.EnvironmentDiffuseScale = 0.8
	Lighting.EnvironmentSpecularScale = 0.5
	Lighting.FogColor = Color3.fromRGB(66, 54, 100)
	Lighting.FogEnd = 1600
	Lighting.FogStart = 560

	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atmosphere.Density = 0.3
	atmosphere.Offset = 0.25
	atmosphere.Haze = 1.7
	atmosphere.Glare = 0 -- glare is what smeared the horizon into white
	atmosphere.Color = Color3.fromRGB(196, 182, 228)
	atmosphere.Decay = Color3.fromRGB(102, 84, 146)
	atmosphere.Parent = Lighting

	-- No skybox textures: leaving the faces blank lets Roblox render its own
	-- time-of-day gradient, which at 19:24 is the violet-into-orange band we
	-- want. It needs no uploaded assets, so a fresh place looks right on the
	-- first Play. Stars fade in as the sun drops.
	local sky = Lighting:FindFirstChildOfClass("Sky") or Instance.new("Sky")
	sky.StarCount = 6000
	sky.CelestialBodiesShown = true
	sky.SunAngularSize = 12
	sky.MoonAngularSize = 14
	sky.Parent = Lighting

	--[[
		Post-processing, deliberately restrained. Bloom above a HIGH threshold
		only catches genuinely emissive surfaces, so crystals glow and everything
		else keeps its edges — the previous low threshold bloomed the entire
		frame.
	]]
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect") or Instance.new("BloomEffect")
	bloom.Intensity = 0.35
	bloom.Size = 20
	bloom.Threshold = 1.9
	bloom.Parent = Lighting

	local grade = Lighting:FindFirstChildOfClass("ColorCorrectionEffect") or Instance.new("ColorCorrectionEffect")
	grade.Brightness = -0.03
	grade.Contrast = 0.1
	grade.Saturation = 0.12
	grade.TintColor = Color3.fromRGB(240, 236, 255)
	grade.Parent = Lighting

	-- Sun rays across a low sun turn into a white wash; keep them barely there.
	local rays = Lighting:FindFirstChildOfClass("SunRaysEffect") or Instance.new("SunRaysEffect")
	rays.Intensity = 0.02
	rays.Spread = 0.4
	rays.Parent = Lighting
end

local function buildHub(parent: Instance)
	local hub = Build.folder("Hub", parent)

	-- Sea plane so the island reads as an island.
	Build.part({
		size = Vector3.new(2400, 4, 2400),
		position = Vector3.new(0, PlotConfig.GROUND_Y - 6, 0),
		color = PlotConfig.COLORS.water,
		material = Enum.Material.Glass,
		transparency = 0.35,
		reflectance = 0.35, -- catches the sky, so water reads as water
		name = "Sea",
		parent = hub,
	})

	Build.disc(PlotConfig.HUB_RADIUS, 6, Vector3.new(0, PlotConfig.GROUND_Y - 3, 0), PlotConfig.COLORS.hubGround, hub).Name =
		"HubFloor"
	Build.disc(PlotConfig.HUB_RADIUS + 5, 3, Vector3.new(0, PlotConfig.GROUND_Y - 5, 0), PlotConfig.COLORS.hubTrim, hub).Name =
		"HubTrim"

	-- Spawn pad in the hub centre.
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HubSpawn"
	spawn.Size = Vector3.new(22, 1, 22)
	spawn.Position = Vector3.new(0, PlotConfig.GROUND_Y + 0.5, 0)
	spawn.Anchored = true
	spawn.CanCollide = true
	spawn.Duration = 0
	spawn.Neutral = true
	spawn.Color = PlotConfig.COLORS.hubTrim
	spawn.Material = Enum.Material.Neon
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.Parent = hub

	-- The Arena: a raised ring at the hub centre where events run.
	local arena = Build.folder("Arena", hub)
	-- The Arena floor sits inside a bright ring, so the fighting ground is
	-- legible as its own place rather than more hub.
	Build.disc(38, 4, Vector3.new(0, PlotConfig.GROUND_Y + 0.9, 0), PlotConfig.COLORS.hubTrim, arena).Name = "ArenaRing"
	Build.disc(34, 4, Vector3.new(0, PlotConfig.GROUND_Y + 1, 0), PlotConfig.COLORS.arenaFloor, arena).Name = "ArenaFloor"
	for i = 1, 10 do
		local angle = (i - 1) / 10 * math.pi * 2
		local pillar = Build.part({
			size = Vector3.new(4, 20, 4),
			position = Vector3.new(math.cos(angle) * 38, PlotConfig.GROUND_Y + 10, math.sin(angle) * 38),
			color = PlotConfig.COLORS.altarStone,
			material = Enum.Material.Slate,
			name = "Pillar",
			parent = arena,
		})
		local crystal = Build.part({
			size = Vector3.new(3, 5, 3),
			position = pillar.Position + Vector3.new(0, 12, 0),
			color = PlotConfig.COLORS.hubTrim,
			material = Enum.Material.Neon,
			shape = Enum.PartType.Ball,
			canCollide = false,
			name = "PillarCrystal",
			parent = arena,
		})
		Build.glow(crystal, PlotConfig.COLORS.hubTrim, 14, 1.0)
	end

	local banner = Build.part({
		size = Vector3.new(28, 1, 6),
		position = Vector3.new(0, PlotConfig.GROUND_Y + 16, 0),
		transparency = 1,
		canCollide = false,
		name = "ArenaBanner",
		parent = arena,
	})
	Build.label(banner, "THE ARENA", Vector2.new(400, 90), 0, 260)

	--[[
		Leaderboard pillars, flanking the spawn.

		A board that only exists in a menu is a board nobody reads. Three slabs
		you walk past on the way out of the hub turn "am I still top ten?" into
		something you check without meaning to — which is the entire point of
		having leaderboards at all.

		LeaderboardService fills the text; this only builds the furniture.
	]]
	local boards = Build.folder("Boards", hub)
	for i, spec in ipairs({
		{ key = "collection", title = "COLLECTION", angle = -0.42 },
		{ key = "power", title = "STRONGEST BEAST", angle = 0 },
		{ key = "ascension", title = "ASCENSIONS", angle = 0.42 },
	}) do
		local radius = 62
		local position = Vector3.new(math.sin(spec.angle) * radius, PlotConfig.GROUND_Y, math.cos(spec.angle) * radius)

		Build.part({
			size = Vector3.new(26, 2, 10),
			cframe = CFrame.lookAt(position + Vector3.new(0, 1, 0), Vector3.new(0, PlotConfig.GROUND_Y + 1, 0)),
			color = PlotConfig.COLORS.altarStone,
			material = Enum.Material.Slate,
			name = "BoardBase",
			parent = boards,
		})
		local slab = Build.part({
			size = Vector3.new(26, 22, 1.6),
			cframe = CFrame.lookAt(position + Vector3.new(0, 13, 0), Vector3.new(0, PlotConfig.GROUND_Y + 13, 0)),
			color = Color3.fromRGB(28, 22, 46),
			material = Enum.Material.Slate,
			name = "Board_" .. spec.key,
			parent = boards,
		})
		Build.part({
			size = Vector3.new(27, 23, 1),
			cframe = slab.CFrame * CFrame.new(0, 0, 0.6),
			color = PlotConfig.COLORS.hubTrim,
			material = Enum.Material.Neon,
			transparency = 0.72,
			canCollide = false,
			name = "BoardGlow",
			parent = boards,
		})

		-- One surface, rendered only from the readable side.
		local surface = Instance.new("SurfaceGui")
		surface.Name = "Face"
		surface.Face = Enum.NormalId.Back
		surface.CanvasSize = Vector2.new(520, 440)
		surface.LightInfluence = 0
		surface.MaxDistance = 220
		surface.Adornee = slab
		surface.Parent = slab

		local heading = Instance.new("TextLabel")
		heading.Size = UDim2.new(1, 0, 0, 64)
		heading.BackgroundTransparency = 1
		heading.Font = Enum.Font.FredokaOne
		heading.TextScaled = true
		heading.TextColor3 = Color3.fromRGB(255, 215, 130)
		heading.Text = spec.title
		heading.Parent = surface

		local rows = Instance.new("TextLabel")
		rows.Name = "Rows"
		rows.Size = UDim2.new(1, -32, 1, -76)
		rows.Position = UDim2.fromOffset(16, 70)
		rows.BackgroundTransparency = 1
		rows.Font = Enum.Font.GothamBold
		rows.TextSize = 26
		rows.TextColor3 = Color3.fromRGB(236, 232, 255)
		rows.TextXAlignment = Enum.TextXAlignment.Left
		rows.TextYAlignment = Enum.TextYAlignment.Top
		rows.Text = "loading…"
		rows.Parent = surface
	end

	-- Paths from the hub out to each plot, so the world reads as connected.
	local paths = Build.folder("Paths", hub)
	for i = 1, PlotConfig.PLOT_COUNT do
		local angle = (i - 1) / PlotConfig.PLOT_COUNT * math.pi * 2
		local inner = PlotConfig.HUB_RADIUS
		local outer = PlotConfig.PLOT_RING_RADIUS - PlotConfig.PLOT_SIZE / 2
		local length = outer - inner
		local mid = inner + length / 2
		Build.part({
			size = Vector3.new(14, 1.5, length),
			cframe = CFrame.lookAt(
				Vector3.new(math.cos(angle) * mid, PlotConfig.GROUND_Y - 0.5, math.sin(angle) * mid),
				Vector3.new(0, PlotConfig.GROUND_Y - 0.5, 0)
			),
			color = PlotConfig.COLORS.path,
			material = Enum.Material.Sandstone,
			name = "Path",
			parent = paths,
		})
	end

	return hub
end

function WorldBuilder.build(): Folder
	local existing = workspace:FindFirstChild("FaBWorld")
	if existing then
		existing:Destroy()
	end

	local world = Build.folder("FaBWorld", workspace)
	buildSky()
	buildHub(world)
	Build.folder("Plots", world)

	-- Remove the default baseplate if the place still has one.
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end

	return world
end

return WorldBuilder
