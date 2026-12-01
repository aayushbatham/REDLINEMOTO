--!strict
-- Road furniture that every client and the server agree on. Studs (1 stud = 0.28 m); the temporary test
-- road runs along +X between z = -40 and z = 8.

local WorldConfig = {
	tunnel = {
		fromX = 2400,
		toX = 7440, -- 5040 studs, about 1.4 km
		leftZ = -42, -- inner faces of the walls
		rightZ = 10,
		height = 22, -- clearance, about 6 m
		wall = 3,
		lampSpacing = 48,
		lampRange = 44,
		lampDraw = 700, -- studs around the camera where the lamps actually give light
	},

	-- lamps along the open road, alternating sides
	streetLights = {
		spacing = 90,
		height = 30,
		reach = 7, -- how far the head hangs in over the road
		range = 60,
		brightness = 9,
	},

	-- how the tunnel sounds to you (applied to engine, wind, rain and thunder)
	acoustics = {
		decayTime = 3.9, -- s
		decayRatio = 0.55,
		earlyDelay = 0.036, -- first bounce off the walls
		lateDelay = 0.06,
		highCut = 6200,
		wetLevel = -2, -- dB
		echoDelay = 0.11, -- the slap back down the tube
		echoFeedback = 0.34,
		echoLevel = -12, -- dB
		louder = 0.22, -- engine and wind gain inside
	},
}

return table.freeze(WorldConfig)
