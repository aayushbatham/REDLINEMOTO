--!strict
-- Tunables for the rider camera (Phase 1.5). Units are studs unless noted.

local FirstPersonConfig = {
	-- Camera sits at the eyes, not at the centre of the head. Character-local space (+Y up, -Z forward).
	eyeOffset = Vector3.new(0, 0.15, -0.55),
	fieldOfView = 70,

	-- hold-to-zoom (see Keybinds.zoom)
	zoom = {
		magnification = 2.2,
		response = 11, -- higher = faster ease in and out
	},

	startInFirstPerson = true,
	thirdPerson = {
		minZoom = 6,
		maxZoom = 18,
		defaultZoom = 10,
		shoulderOffset = 2.4, -- studs the camera sits to one side (C swaps sides)
		shoulderHeight = 0.3,
	},

	-- Body awareness: every character part stays visible in first person except these.
	hiddenPartNames = {
		Head = true,
	},

	-- First-person head motion ("inside the head" body-cam feel). Angles in degrees.
	headMotion = {
		enabled = true,
		walkSpeedRef = 11, -- studs/s at which the full walk cycle amplitude applies
		stepFrequency = 1.9, -- steps per second at walkSpeedRef
		bobVertical = 0.11, -- studs, per step
		bobLateral = 0.06, -- studs, per stride
		bobRoll = 0.9, -- degrees, per stride
		bobPitch = 0.6, -- degrees, per step (nod on each footfall)
		breathAmplitude = 0.018, -- studs
		breathPitch = 0.25, -- degrees
		breathRate = 0.24, -- breaths per second
		turnRoll = 2.2, -- degrees of roll per rad/s of yaw rate (lean into turns)
		turnRollMax = 4,
		strafeRoll = 1.6, -- degrees at full sideways speed
		landDip = 0.35, -- studs, scaled by fall speed
		smoothing = 10, -- higher = snappier
		-- added on top while sprinting (scaled 0..1 by how fast you run)
		sprint = {
			bob = 0.8, -- extra bob
			roll = 1.3, -- extra side-to-side roll
			cadence = 0.2, -- quicker steps
			impactDeg = 0.9, -- jolt on each footfall
			shakeDeg = 0.6, -- ragged shake
			leanDeg = 2.5, -- head pitched into the run
			hardBreathRate = 0.8, -- breaths per second when out of breath
			hardBreath = 2.8, -- extra depth of breathing
		},
	},

	helmet = {
		-- Model in ReplicatedStorage.Assets whose WorldPivot is the eye point, LookVector forward.
		interiorAssetName = "HelmetInterior",
		visorTint = Color3.fromRGB(238, 241, 250),
		visorBrightness = -0.04,
		visorContrast = 0.04,
	},
}

return table.freeze(FirstPersonConfig)
