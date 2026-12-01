--!strict
-- Time of day, weather, wind, rain and storm settings. The server decides the current time and weather
-- (attributes on ReplicatedStorage.Weather); every client draws it from these numbers.

local rgb = Color3.fromRGB

local WeatherConfig = {
	defaultTime = "day",
	defaultWeather = "clear",
	order = {
		times = { "dawn", "day", "sunset", "night" },
		weathers = { "clear", "cloudy", "drizzle", "rain", "storm" },
		winds = { "auto", "calm", "breeze", "gale" },
	},

	times = {
		dawn = {
			clock = 6.5, brightness = 2.4, exposure = 0.18, night = 0.25,
			ambient = rgb(72, 66, 72), outdoor = rgb(124, 110, 106),
			air = rgb(216, 190, 176), decay = rgb(150, 110, 96), tint = rgb(255, 234, 218),
		},
		day = {
			clock = 15.9, brightness = 3.6, exposure = 0.18, night = 0,
			ambient = rgb(78, 76, 76), outdoor = rgb(128, 126, 124),
			air = rgb(204, 210, 218), decay = rgb(146, 134, 122), tint = rgb(255, 246, 236),
		},
		sunset = {
			clock = 17.9, brightness = 2.7, exposure = 0.14, night = 0.2,
			ambient = rgb(76, 62, 62), outdoor = rgb(134, 102, 86),
			air = rgb(224, 170, 128), decay = rgb(164, 88, 58), tint = rgb(255, 224, 198),
		},
		night = {
			-- moonlit, brighter than a real night so the road can still be read
			clock = 0.3, brightness = 2.2, exposure = 0.55, night = 1,
			ambient = rgb(66, 74, 100), outdoor = rgb(94, 108, 142),
			air = rgb(44, 54, 76), decay = rgb(20, 26, 40), tint = rgb(214, 224, 255),
		},
	},

	-- dim: how much cloud takes the light away; wind in m/s
	weathers = {
		clear = { rain = 0, dim = 0, cover = 0.52, thickness = 0.5, density = 0.29, haze = 1.8, wind = 2.5, storm = false },
		cloudy = { rain = 0, dim = 0.35, cover = 0.8, thickness = 0.7, density = 0.33, haze = 2.4, wind = 6, storm = false },
		drizzle = { rain = 0.25, dim = 0.45, cover = 0.88, thickness = 0.76, density = 0.37, haze = 2.8, wind = 5, storm = false },
		rain = { rain = 0.65, dim = 0.58, cover = 0.95, thickness = 0.82, density = 0.41, haze = 3.2, wind = 8, storm = false },
		storm = { rain = 1, dim = 0.75, cover = 1, thickness = 0.92, density = 0.45, haze = 3.8, wind = 16, storm = true },
	},

	winds = { calm = 0.5, breeze = 7, gale = 19 }, -- m/s; "auto" follows the weather
	blendSpeed = 0.55, -- how quickly one condition turns into another

	-- falling rain around the camera (studs, studs/s)
	rain = {
		drops = 700, -- at the heaviest
		halfWidth = 34,
		height = 34,
		fallSpeed = 32, -- terminal velocity of a large drop, about 9 m/s
		exposure = 0.026, -- s: streak length = speed relative to you * this
		width = 0.022,
		splashes = 70,
	},

	-- drops on the helmet visor (screen pixels)
	visor = {
		maxDrops = 150,
		perSecond = 38, -- new drops at full rain when stationary
		speedBonus = 1 / 18, -- more hits per m/s of airspeed
		gravity = 330, -- px/s^2
		airPush = 1.35, -- px/s^2 per (m/s)^2 of airflow
		adhesion = 150, -- how hard a 6 px drop holds on
		drag = 4.5,
		life = 22, -- s before a still drop dries
	},

	storm = {
		interval = { 5, 15 }, -- s between strikes
		distance = { 200, 2400 }, -- m
	},

	wetGripLoss = 0.3, -- share of tyre grip lost on a soaked road
	soakTime = 18, -- s of full rain to soak the road
	dryTime = 75,

	sounds = {
		-- Pro Sound Effects (licensed to Roblox experiences)
		rain = "rbxassetid://9112793871", -- heavy rain on concrete, loop
		visor = "rbxassetid://9112856553", -- rain on a window, loop (heard inside the helmet)
		-- Creator Store, publisher MSDLF
		thunderClose = "rbxassetid://91289467382888",
		thunderRoll = "rbxassetid://72113341430811",
		thunderFar = "rbxassetid://105118686124791",
	},
}

return table.freeze(WeatherConfig)
