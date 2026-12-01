--!strict
-- Owns the time of day, weather and wind for everyone, and calls lightning during storms. Changes come
-- from the developer menu and are only accepted from developers (anyone in Studio, otherwise the owner).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.WeatherConfig)

local WeatherService = {}

local rng = Random.new()

local function allowed(player: Player): boolean
	return RunService:IsStudio()
		or (game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId)
end

function WeatherService.start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local request = remotes:WaitForChild("WeatherRequest") :: RemoteEvent
	local lightning = remotes:WaitForChild("Lightning") :: RemoteEvent

	local state = Instance.new("Folder")
	state.Name = "Weather"
	state:SetAttribute("Time", Config.defaultTime)
	state:SetAttribute("Weather", Config.defaultWeather)
	state:SetAttribute("Wind", "auto")
	state:SetAttribute("WindFrom", 300) -- degrees
	state.Parent = ReplicatedStorage

	local function strike()
		local range = Config.storm.distance
		-- bearing, distance (m), seed for the shape of the bolt
		lightning:FireAllClients(rng:NextNumber(0, 360), rng:NextNumber(range[1], range[2]), rng:NextInteger(1, 1e6))
	end

	request.OnServerEvent:Connect(function(player, kind: any, value: any)
		if not allowed(player) or typeof(kind) ~= "string" then
			return
		end
		if kind == "Time" and typeof(value) == "string" and (Config.times :: any)[value] then
			state:SetAttribute("Time", value)
		elseif kind == "Weather" and typeof(value) == "string" and (Config.weathers :: any)[value] then
			state:SetAttribute("Weather", value)
		elseif kind == "Wind" and typeof(value) == "string" and table.find(Config.order.winds, value) then
			state:SetAttribute("Wind", value)
		elseif kind == "WindFrom" and typeof(value) == "number" and value == value then
			state:SetAttribute("WindFrom", value % 360)
		elseif kind == "Strike" then
			strike()
		end
	end)

	task.spawn(function()
		while true do
			task.wait(rng:NextNumber(Config.storm.interval[1], Config.storm.interval[2]))
			local weather = (Config.weathers :: any)[state:GetAttribute("Weather")]
			if weather and weather.storm then
				strike()
			end
		end
	end)
end

return WeatherService
