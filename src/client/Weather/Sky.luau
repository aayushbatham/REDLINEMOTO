--!strict
-- Turns the blended weather into light: sun and moon, haze, clouds, colour grade, and a darker, glossier
-- road when it is wet.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Graphics = require(ReplicatedStorage.Shared.Config.GraphicsConfig)
local Weather = require(script.Parent.Weather)
local Tunnel = require(script.Parent.Parent.World.Tunnel)

local Sky = {}

local rgb = Color3.fromRGB

local function grey(colour: Color3, amount: number): Color3
	local v = colour.R * 0.3 + colour.G * 0.59 + colour.B * 0.11
	return colour:Lerp(Color3.new(v, v, v), amount)
end

-- road surfaces to wet: the baseplate and the asphalt of the test track (parts stream in and out)
local function roads(): { BasePart }
	local list = {}
	local base = workspace:FindFirstChild("Baseplate")
	if base and base:IsA("BasePart") then
		table.insert(list, base)
	end
	local track = workspace:FindFirstChild("RLM_TestTrack")
	if track then
		for _, d in track:GetDescendants() do
			if d:IsA("BasePart") and d.Material == Enum.Material.Asphalt then
				table.insert(list, d)
			end
		end
	end
	return list
end

local function wetRoads(wetness: number)
	for _, part in roads() do
		local dry = part:GetAttribute("RedlineDryColor")
		if not dry then
			dry = if part.Name == "Baseplate" and Graphics.ground then Graphics.ground.color else part.Color
			part:SetAttribute("RedlineDryColor", dry)
		end
		part.Color = (dry :: Color3):Lerp(Color3.new(0, 0, 0), 0.38 * wetness)
		part.Reflectance = 0.16 * wetness
	end
end

function Sky.start()
	local atmosphere = Lighting:WaitForChild("Atmosphere", 10) :: Atmosphere?
	local grade = Lighting:WaitForChild("RedlineGrade", 10) :: ColorCorrectionEffect?
	local rays = Lighting:FindFirstChildOfClass("SunRaysEffect")
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
	local roadTimer = 0

	RunService.Heartbeat:Connect(function(dt)
		local look = Weather.look()
		local dim, night = look.dim, look.night

		Lighting.ClockTime = look.clock
		local gloom = dim * (1 - 0.65 * night) -- cloud takes less from a night that is already dark
		Lighting.Brightness = look.brightness * (1 - 0.65 * gloom)
		Lighting.ExposureCompensation = look.exposure - 0.1 * gloom
		Lighting.Ambient = grey(look.ambient, dim * 0.8)
		Lighting.OutdoorAmbient = grey(look.outdoor, dim * 0.8):Lerp(rgb(0, 0, 0), 0.18 * gloom)

		-- inside the tunnel: lamp-coloured fill light, the eyes open up, no haze
		local inside = Tunnel.shelter()
		if inside > 0 then
			Lighting.Ambient = Lighting.Ambient:Lerp(rgb(92, 74, 56), inside)
			Lighting.ExposureCompensation += (0.35 - Lighting.ExposureCompensation) * inside
		end

		if atmosphere then
			local overcast = rgb(158, 158, 158):Lerp(rgb(20, 22, 26), night)
			atmosphere.Density = look.density * (1 - 0.3 * night) -- keep the headlight's reach at night
				* (1 - 0.75 * inside)
			atmosphere.Haze = look.haze
			atmosphere.Color = look.air:Lerp(overcast, dim)
			atmosphere.Decay = look.decay:Lerp(overcast, dim)
			atmosphere.Glare = Graphics.atmosphere.Glare * (1 - dim)
		end
		local clouds = workspace.Terrain:FindFirstChildOfClass("Clouds")
		if clouds then
			clouds.Cover = look.cover
			clouds.Density = look.thickness
			clouds.Color = rgb(255, 252, 248):Lerp(rgb(140, 140, 142), dim):Lerp(rgb(36, 40, 50), night * 0.85)
		end
		if grade then
			grade.TintColor = look.tint:Lerp(rgb(238, 238, 240), dim * (1 - night))
			grade.Saturation = Graphics.grade.Saturation - 0.5 * dim - 0.08 * night
		end
		if rays then
			rays.Intensity = Graphics.sunRays.Intensity * (1 - dim) * (1 - night)
		end
		if bloom then
			-- at night lamps and reflectors glow
			bloom.Intensity = Graphics.bloom.Intensity + 0.25 * night
			bloom.Threshold = Graphics.bloom.Threshold - 0.35 * night
		end

		roadTimer += dt
		if roadTimer > 0.4 then
			roadTimer = 0
			wetRoads(Weather.wetness())
		end
	end)
end

return Sky
