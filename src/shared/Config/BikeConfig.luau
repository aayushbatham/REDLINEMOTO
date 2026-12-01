--!strict
-- Motorcycle specification and tuning.
-- Physics values are SI (metres, kg, N, N·m). Rig geometry is in studs in the "bike frame":
-- origin on the ground midway between the axles, +X right, +Y up, -Z forward (1 stud = 0.28 m).
-- Replacing the bike means replacing `spec` (data sheet) and `rig` (from tools/blender export).

local BikeConfig = {
	studsPerMetre = 1 / 0.28,
	tag = "RedlineBike",
	mountDistance = 10, -- studs
	telemetryRate = 20, -- Hz, owner -> server -> everyone else (visual state only)

	spec = {
		name = "CBR650R",
		mass = 283, -- 208 kg wet bike + 75 kg rider
		wheelbase = 1.447,
		cgHeight = 0.62,
		pitchInertia = 70,
		frontWheelRadius = 0.301,
		rearWheelRadius = 0.315,
		rakeDeg = 25.5,
		swingarmLength = 0.562,

		suspension = {
			frontStiffness = 22000,
			rearStiffness = 22000,
			frontDamping = 2100,
			rearDamping = 2100,
			frontTravel = 0.12,
			rearTravel = 0.125,
			bumpStiffness = 150000,
		},

		engine = {
			idleRpm = 1300,
			redlineRpm = 12000,
			limiterRpm = 12500,
			launchRpm = 6000, -- clutch holds the engine here for a full-throttle start
			inertia = 0.03, -- kg·m² (crank + clutch)
			brakingTorque = 32, -- N·m of engine braking at redline, throttle closed
			brakingFloor = 0.3, -- share of it still there at low revs
			brakingFadeThrottle = 0.18, -- throttle opening at which it has gone
			slipperTorque = 36, -- N·m the slipper clutch passes when a downshift over-revs the engine
			overRevRpm = 700, -- how far past the limiter the needle can be dragged
			starter = {
				crankPeriod = 0.33, -- s per turn of the starter; matches SoundConfig.starter's crank clip
				crankRpm = 320,
				flareRpm = 1400, -- revs above idle just after it catches
				flareTime = 0.9,
				-- how likely it is to catch after 1, 2, 3, 4 or 5 cranks
				crankWeights = { 0.3, 0.34, 0.23, 0.09, 0.04 },
			},
			-- rpm, N·m (inline four: 64 N·m @ 8500, 70 kW @ 12000)
			torqueCurve = {
				{ 1000, 36 }, { 2000, 44 }, { 3000, 50 }, { 4000, 53 }, { 5000, 56 }, { 6000, 58 },
				{ 7000, 61 }, { 8000, 63.5 }, { 8500, 64 }, { 9000, 63 }, { 10000, 61 },
				{ 11000, 58.5 }, { 12000, 55.7 }, { 12500, 50 },
			},
		},

		gearbox = {
			primary = 1.690,
			ratios = { 3.071, 2.352, 1.888, 1.560, 1.370, 1.214 },
			final = 2.800, -- 42/15
			efficiency = 0.92,
			shiftTime = 0.12,
		},

		brakes = {
			-- fraction of total weight each brake can demand at full lever
			frontForce = 0.85,
			rearWithFront = 0.2,
			rearOnly = 0.38,
		},

		aero = { cdA = 0.40, cdATuck = 0.31, tuckRate = 3.5, airDensity = 1.2 }, -- tuck: ducked behind the screen
		tyre = { rollingResistance = 0.015 },

		-- snapping the throttle open in a low gear lifts the front wheel
		wheelie = {
			punchTime = 0.32, -- s: a throttle rise quicker than this counts as sudden
			punch = 0.34, -- how big the sudden rise must be
			minRpm = 3200,
			minKmh = 5,
			maxKmh = 115,
			kickForce = 4200, -- N of extra drive from the driveline snapping tight, 1st gear
			secondGear = 0.82,
			kickTime = 0.45,
			assistKick = 0.8, -- share of that kick the electronics let through
			assistDeg = 22, -- with assists on the electronics hold the front down to about this
			loopDeg = 70, -- past this the bike goes over backwards
			damping = 2.6,
		},

		lean = {
			maxDeg = 48,
			rateLow = 1.6, -- rad/s roll-in at low speed
			rateHigh = 1.1, -- rad/s at high speed (gyroscopic effect)
			responseLow = 9,
			responseHigh = 6.5,
		},
		steering = { lockDeg = 32, counterSteer = 0.07 },
		crashSpeed = 6, -- m/s into an obstacle
	},

	-- Tyre grip coefficient by surface material (anything not listed counts as ordinary road).
	grip = {
		default = 1.1,
		byMaterial = {
			Asphalt = 1.15, Concrete = 1.1, Plastic = 1.1, SmoothPlastic = 1.0, Pavement = 1.05,
			Brick = 0.95, Cobblestone = 0.85, Wood = 0.85, Metal = 0.7, Pebble = 0.7,
			Grass = 0.55, LeafyGrass = 0.55, Ground = 0.6, Sand = 0.45, Mud = 0.4,
			Snow = 0.25, Ice = 0.1, Glacier = 0.15,
		},
	},

	rig = {
		-- bounding-box centre of every visual part in the bike frame; used to recover the bike frame
		partCentres = {
			RLM_Bodywork = Vector3.new(-0.0002, 2.3345, 0.5007),
			RLM_Dash = Vector3.new(-0.193, 3.4978, -2.0692),
			RLM_Engine = Vector3.new(0.0103, 2.0795, -0.2786),
			RLM_ForkLowers = Vector3.new(-0.002, 1.8721, -2.1363),
			RLM_Frame = Vector3.new(-0.0003, 2.27, 0.0708),
			RLM_FrontDisc = Vector3.new(0.0005, 1.0837, -2.5856),
			RLM_FrontWheel = Vector3.new(-0.0067, 1.0837, -2.5856),
			RLM_Glass = Vector3.new(-0.0002, 3.3902, -2.3123),
			RLM_Headlights = Vector3.new(-0.0003, 2.8441, -2.4351),
			RLM_IndicatorL = Vector3.new(-0.698, 2.5498, 0.6575),
			RLM_IndicatorR = Vector3.new(0.6975, 2.5506, 0.6575),
			RLM_RearDisc = Vector3.new(0.2817, 1.1238, 2.5869),
			RLM_RearWheel = Vector3.new(-0.0702, 1.1238, 2.5896),
			RLM_SteeringHead = Vector3.new(0.0268, 2.7384, -1.5188),
			RLM_Swingarm = Vector3.new(-0.0336, 1.586, 1.5173),
			RLM_Taillights = Vector3.new(-0.0003, 3.1281, 2.7806),
		},
		steeringPivot = Vector3.new(0, 2.371, -1.815),
		steeringAxis = Vector3.new(0, 0.9027, 0.4302), -- up and back (rake)
		frontAxle = Vector3.new(0, 1.086, -2.584),
		swingarmPivot = Vector3.new(0, 1.247, 0.577),
		rearAxle = Vector3.new(0, 1.125, 2.584),

		-- the TFT instrument panel (measured from the source model): centre of the glass, the direction it
		-- faces, its size, and how far in front of it the live display is drawn
		screen = {
			position = Vector3.new(0, 3.483, -2.06),
			normal = Vector3.new(0, 0.6157, 0.788),
			size = Vector2.new(0.57, 0.265),
			lift = 0.022,
		},

		-- rider contact points
		seat = Vector3.new(0, 2.92, 1.05),
		gripLeft = Vector3.new(-0.97, 3.37, -1.25),
		gripRight = Vector3.new(0.97, 3.37, -1.25),
		pegLeft = Vector3.new(-0.84, 1.25, 0.98),
		pegRight = Vector3.new(0.84, 1.25, 0.98),
		footDown = Vector3.new(-1.3, 0.05, 0.35), -- left foot on the ground when stopped
		torsoLeanDeg = 30,
		tuckLeanDeg = 28, -- further forward when ducked

		-- parked: leaning on the side stand with the bars turned (left side)
		stand = {
			leanDeg = 11,
			top = Vector3.new(-0.45, 1.35, 0.7), -- hinge on the frame (bike frame)
			foot = Vector3.new(-1.55, 0.08, 0.95), -- where it meets the road (upright ground coordinates)
			steerDeg = -20,
		},

		-- invisible physics body (parked collision); riding collisions use the sweep box
		chassisOffset = Vector3.new(0, 2.1, 0),
		chassisSize = Vector3.new(1.1, 2.2, 6.4),
		sweepOffset = Vector3.new(0, 2.3, 0),
		sweepSize = Vector3.new(1.0, 1.6, 6.2),
	},

	camera = {
		fieldOfView = 72,
		-- helmet-camera eye point in the bike frame (studs), independent of avatar proportions
		eyePosition = Vector3.new(0, 4.95, 0.15),
		tuckEyePosition = Vector3.new(0, 4.38, -0.5),
		tuckPitchDeg = 5, -- looks up the road when ducked
		chaseShoulder = 2.6, -- studs the third-person view sits to one side
		rollFraction = 0.45, -- how much of the lean the rider's head follows
		basePitchDeg = -12,
		mouseSensitivity = 0.0035,
		recenterDelay = 1.6,
		chaseDistance = 13,
		chaseMinDistance = 8,
		chaseMaxDistance = 30,
		chaseHeight = 6,
	},
}

return table.freeze(BikeConfig)
