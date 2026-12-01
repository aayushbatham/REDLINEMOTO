--!strict
-- The look of the game: lighting, post effects, film grain and the eye-like depth of field.
-- Roblox does not run custom shaders; this is everything the engine's lighting and effects offer.
-- (Lighting.LightingStyle = Realistic is a place setting and is saved with the place, not set here.)

local GraphicsConfig = {
	-- late afternoon, central Europe
	lighting = {
		ClockTime = 15.9,
		GeographicLatitude = 47,
		Brightness = 3.6,
		ExposureCompensation = 0.18,
		Ambient = Color3.fromRGB(78, 76, 76),
		OutdoorAmbient = Color3.fromRGB(128, 126, 124),
		EnvironmentDiffuseScale = 1,
		EnvironmentSpecularScale = 1,
		ShadowSoftness = 0.05, -- crisp sun shadows
		GlobalShadows = true,
	},

	atmosphere = {
		Density = 0.29,
		Offset = 0.2,
		Color = Color3.fromRGB(204, 210, 218),
		Decay = Color3.fromRGB(146, 134, 122),
		Glare = 0.55,
		Haze = 1.8,
	},

	-- the plain template baseplate is dressed as tarmac while the game runs; nil to leave it alone
	ground = {
		name = "Baseplate",
		material = Enum.Material.Asphalt,
		color = Color3.fromRGB(78, 78, 80),
	},

	clouds = { Cover = 0.56, Density = 0.55, Color = Color3.fromRGB(255, 252, 248) },

	-- only bright things (sky, sun, glints, the dash) bleed light
	bloom = { Intensity = 0.65, Size = 34, Threshold = 1.3 },

	sunRays = { Intensity = 0.09, Spread = 0.8 },

	grade = {
		Brightness = -0.01,
		Contrast = 0.13,
		Saturation = -0.04, -- photographs are less saturated than game defaults
		TintColor = Color3.fromRGB(255, 246, 236),
	},

	-- film grain by t003z: fresh random pixels tiled over the screen.
	-- Needs Experience Settings > Security > Allow Mesh / Image APIs; otherwise the fallback layers show.
	grain = {
		enabled = true,
		resolution = 200,
		monochrome = false,
		opacity = 0.04, -- 0 = invisible, 1 = solid noise
		update = 1 / 60,
		scale = 1.2,
		frames = 8, -- made once and shuffled, so no per-frame pixel generation
		fallbackTiles = { 64, 104 }, -- px, built-in noise layers; together they reach the same opacity
	},

	-- what makes speed feel like speed (rider camera only)
	speed = {
		from = 30, -- km/h where the effects begin
		full = 220, -- km/h where they are strongest
		fovBoost = 24, -- degrees the view widens
		jitter = 0.01, -- studs of road vibration
		shakeDeg = 0.1, -- fast nod from the road
		buffetDeg = 0.25, -- slow rocking from the wind
		tuck = 0.15, -- studs the head settles forward and down by itself (Shift ducks properly)
	},

	-- Roblox has no true motion blur: a full-view blur from head / bike turning rate and speed
	motionBlur = {
		enabled = true,
		speed = 2.6, -- blur size at full speed
		turnFrom = 0.7, -- rad/s of view rotation before turning blurs
		turnGain = 5,
		turnMax = 12,
	},

	-- visual-only scenery beside the temporary test track, built around the camera (no collision).
	-- Set to nil once the real highway exists.
	roadside = {
		fromX = 24,
		toX = 17400,
		leftZ = -41, -- just outside the road edges
		rightZ = 9,
		ahead = 1500, -- studs drawn in front of and behind the camera
		behind = 250,
		postSpacing = 24,
		treeSpacing = 34,
		gantrySpacing = 620,
		vergeLength = 128,
	},

	-- Depth of field, only while zooming: client/ThirdParty/RealisticDOF focuses on the middle of the
	-- view; client/Camera/Focus fades the blur in with the zoom.
	depthOfField = {
		enabled = true,
		transitionTime = 0.16, -- s, how quickly the focus settles
		zoomNear = 0.85, -- foreground blur at full zoom
		zoomFar = 0.9, -- background blur at full zoom
		zoomRadius = 0.25, -- the sharp zone is this fraction of the focus distance
		zoomMinRadius = 4, -- studs
		dashAngle = 11, -- degrees: looking this close to the bike display focuses on it
	},
}

return table.freeze(GraphicsConfig)
