--!strict
-- This client's view of the weather: blends toward what the server asks for, and works out gusting wind
-- and how wet the road is. Other weather modules read it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.WeatherConfig)

local Weather = {}

export type Look = { [string]: any }

local STUDS = 1 / 0.28

local look: Look = {}
local wetness = 0
local wind = Vector3.zero
local windSpeed = 0

local function lerp(a: any, b: any, t: number): any
	if typeof(a) == "number" then
		return a + (b - a) * t
	end
	return (a :: Color3):Lerp(b, t)
end

-- blended numbers and colours of the current time and weather
function Weather.look(): Look
	return look
end

function Weather.rain(): number
	return look.rain or 0
end

function Weather.night(): number
	return look.night or 0
end

function Weather.wetness(): number
	return wetness
end

-- wind velocity in studs per second
function Weather.wind(): Vector3
	return wind
end

function Weather.start()
	local state = ReplicatedStorage:WaitForChild("Weather")

	local function target(): (Look, number)
		local time = (Config.times :: any)[state:GetAttribute("Time")] or (Config.times :: any)[Config.defaultTime]
		local weather = (Config.weathers :: any)[state:GetAttribute("Weather")]
			or (Config.weathers :: any)[Config.defaultWeather]
		local result: Look = {}
		for key, value in time do
			result[key] = value
		end
		for key, value in weather do
			if typeof(value) == "number" then
				result[key] = value
			end
		end
		local chosen = (Config.winds :: any)[state:GetAttribute("Wind")]
		return result, chosen or weather.wind
	end

	local first, speed = target()
	look, windSpeed = first, speed

	RunService.Heartbeat:Connect(function(dt)
		local goal, goalWind = target()
		local k = 1 - math.exp(-Config.blendSpeed * dt)
		for key, value in goal do
			if key == "clock" then
				-- take the short way round midnight
				local delta = (value - look.clock + 12) % 24 - 12
				look.clock = (look.clock + delta * k) % 24
			else
				look[key] = lerp(look[key], value, k)
			end
		end
		windSpeed += (goalWind - windSpeed) * k

		-- wind blows from the chosen bearing, in gusts
		local t = os.clock()
		local gust = 1 + math.clamp(math.noise(t * 0.23, 4.2) * 1.2, -0.45, 0.7)
		local bearing = math.rad((state:GetAttribute("WindFrom") or 0) + math.noise(t * 0.11, 9.1) * 30)
		wind = Vector3.new(-math.sin(bearing), 0, math.cos(bearing)) * windSpeed * gust * STUDS

		local rain = look.rain
		local change = if rain > 0.05 then rain * dt / Config.soakTime else -dt / Config.dryTime
		wetness = math.clamp(wetness + change, 0, 1)
	end)
end

return Weather
