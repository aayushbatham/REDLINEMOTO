--!strict
-- Weather you hear and the lightning you see: rain around you (and tapping on the helmet), and strikes
-- that flash, draw a bolt, and thunder after the time sound takes to reach you.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Config = require(ReplicatedStorage.Shared.Config.WeatherConfig)
local Weather = require(script.Parent.Weather)
local Tunnel = require(script.Parent.Parent.World.Tunnel)
local Acoustics = require(script.Parent.Parent.Audio.Acoustics)

local Storm = {}

local function output(): AudioDeviceOutput
	local found = SoundService:FindFirstChildOfClass("AudioDeviceOutput")
	if found then
		return found
	end
	local created = Instance.new("AudioDeviceOutput")
	created.Name = "RedlineOutput"
	created.Parent = SoundService
	return created
end

local function player(asset: string, name: string): AudioPlayer
	local p = Instance.new("AudioPlayer")
	p.Name = name
	p.Asset = asset
	p.Volume = 0
	p.Parent = SoundService
	Acoustics.insert(p, output(), p)
	return p
end

local function bolt(origin: Vector3, bearing: number, distance: number, seed: number)
	local rng = Random.new(seed)
	local folder = Instance.new("Folder")
	folder.Name = "RedlineBolt"
	-- drawn nearer than it is, so that haze and view distance don't hide it
	local range = math.clamp(distance / 0.28 * 0.18, 380, 950)
	local direction = Vector3.new(math.sin(math.rad(bearing)), 0, -math.cos(math.rad(bearing)))
	local foot = Vector3.new(origin.X, 0, origin.Z) + direction * range
	local function segment(a: Vector3, b: Vector3, width: number)
		local p = Instance.new("Part")
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Color = Color3.fromRGB(220, 230, 255)
		p.Size = Vector3.new(width, width, (b - a).Magnitude)
		p.CFrame = CFrame.lookAt((a + b) / 2, b)
		p.Parent = folder
	end
	local point = foot + Vector3.new(rng:NextNumber(-60, 60), 520, rng:NextNumber(-60, 60))
	local steps = 14
	for i = 1, steps do
		local aim = point:Lerp(foot, 1 / (steps - i + 1))
		local nextPoint = aim + Vector3.new(rng:NextNumber(-22, 22), 0, rng:NextNumber(-22, 22))
		if i == steps then
			nextPoint = foot
		end
		segment(point, nextPoint, 2.4 * (1 - i / steps * 0.6))
		if rng:NextNumber() < 0.3 then
			local fork = nextPoint + Vector3.new(rng:NextNumber(-70, 70), rng:NextNumber(-60, -20),
				rng:NextNumber(-70, 70))
			segment(nextPoint, fork, 0.9)
		end
		point = nextPoint
	end
	folder.Parent = workspace.CurrentCamera
	task.spawn(function()
		for _, shown in { true, false, true, true, false } do
			for _, d in folder:GetChildren() do
				(d :: BasePart).Transparency = if shown then 0 else 1
			end
			task.wait(0.05)
		end
		folder:Destroy()
	end)
end

-- inHelmet: whether you hear from inside the helmet; airspeed: m/s through the air
function Storm.start(inHelmet: () -> boolean, airflow: () -> Vector3)
	local rain = player(Config.sounds.rain, "RedlineRainSound")
	local visor = player(Config.sounds.visor, "RedlineVisorRainSound")
	for _, p in { rain, visor } do
		p.Looping = true
		p:Play()
	end

	local flash = Instance.new("ColorCorrectionEffect")
	flash.Name = "RedlineFlash"
	flash.Parent = Lighting

	RunService.Heartbeat:Connect(function()
		local strength = Weather.rain()
		local helmet = inHelmet()
		local speed = airflow().Magnitude
		local outside = 1 - Tunnel.shelter()
		-- inside the tunnel only a distant hiss from the mouths is left
		rain.Volume = math.clamp(strength * 1.1, 0, 1) * (if helmet then 0.45 else 0.85) * (0.07 + 0.93 * outside)
		-- drops hammer the shell harder the faster you go
		visor.Volume = if helmet then math.clamp(strength * (0.35 + speed / 45), 0, 1) * outside else 0
	end)

	local lightning = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Lightning") :: RemoteEvent
	lightning.OnClientEvent:Connect(function(bearing: number, distance: number, seed: number)
		local near = 1 / (1 + distance / 900)
		local seen = 1 - 0.93 * Tunnel.shelter() -- little of a flash reaches into the tunnel
		bolt(workspace.CurrentCamera.CFrame.Position, bearing, distance, seed)
		task.spawn(function()
			for _, level in { 0.55, 0.08, 0.4, 0.22, 0.05 } do
				flash.Brightness = level * near * seen
				flash.Contrast = -level * near * seen * 0.35
				task.wait(0.055)
			end
			flash.Brightness, flash.Contrast = 0, 0
		end)
		task.delay(math.min(distance / 343, 7), function()
			local asset = if distance < 650 then Config.sounds.thunderClose
				elseif distance < 1500 then Config.sounds.thunderRoll else Config.sounds.thunderFar
			local thunder = player(asset, "RedlineThunder")
			thunder.Volume = math.clamp(1.6 * near + 0.25, 0, 1.5) * (if inHelmet() then 0.7 else 1)
				* (1 - 0.6 * Tunnel.shelter())
			thunder.Ended:Connect(function()
				thunder:Destroy()
			end)
			thunder:Play()
			task.delay(20, function()
				thunder:Destroy()
			end)
		end)
	end)
end

return Storm
