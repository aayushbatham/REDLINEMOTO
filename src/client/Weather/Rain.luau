--!strict
-- Falling rain simulated drop by drop around the camera. Each drop falls at terminal velocity, is carried
-- by the wind and lands on whatever is under it (road, roof), leaving a splash. It is drawn as a streak
-- along its velocity relative to you, so at speed the rain drives into your face.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.WeatherConfig)
local Weather = require(script.Parent.Weather)
local Tunnel = require(script.Parent.Parent.World.Tunnel)

local Rain = {}

type Drop = { part: Part, position: Vector3, factor: number, floor: number }
type Splash = { part: Part, age: number }

local SPLASH_LIFE = 0.22

local function newPart(name: string, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = Color3.fromRGB(196, 212, 235)
	p.Parent = parent
	return p
end

function Rain.start()
	local cfg = Config.rain
	local camera = workspace.CurrentCamera
	local folder = Instance.new("Folder")
	folder.Name = "RedlineRain"
	folder.Parent = camera

	local rng = Random.new()
	local drops: { Drop } = {}
	local splashes: { Splash } = {}
	local nextSplash = 1
	local active = 0
	local length = 1
	local lastCamera = camera.CFrame.Position
	local cameraVelocity = Vector3.zero

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude

	local function floorUnder(position: Vector3): number
		local hit = workspace:Raycast(Vector3.new(position.X, position.Y + cfg.height, position.Z),
			Vector3.new(0, -cfg.height * 3, 0), params)
		return if hit then hit.Position.Y else -math.huge
	end

	-- a new drop somewhere above, in the volume around `centre`
	local function respawn(drop: Drop, centre: Vector3, anywhere: boolean)
		local x = centre.X + rng:NextNumber(-cfg.halfWidth, cfg.halfWidth)
		local z = centre.Z + rng:NextNumber(-cfg.halfWidth, cfg.halfWidth)
		local low = if anywhere then -0.4 else 0.35
		local position = Vector3.new(x, centre.Y + rng:NextNumber(low, 0.75) * cfg.height, z)
		drop.floor = floorUnder(position)
		if position.Y < drop.floor then
			position = Vector3.new(x, drop.floor + rng:NextNumber(0.5, cfg.height), z)
		end
		drop.position = position
		drop.factor = rng:NextNumber(0.82, 1.18)
	end

	for i = 1, cfg.drops do
		local part = newPart("Drop", folder)
		part.Transparency = 0.52
		part.Size = Vector3.new(cfg.width, cfg.width, 1)
		part.Parent = nil
		drops[i] = { part = part, position = Vector3.zero, factor = 1, floor = 0 }
	end
	for i = 1, cfg.splashes do
		local part = newPart("Splash", folder)
		part.Shape = Enum.PartType.Cylinder
		part.Transparency = 1
		splashes[i] = { part = part, age = SPLASH_LIFE }
	end

	local moved: { BasePart } = {}
	local frames: { CFrame } = {}

	RunService.PreRender:Connect(function(dt)
		dt = math.min(dt, 1 / 20)
		local eye = camera.CFrame.Position
		local step = (eye - lastCamera) / math.max(dt, 1e-3)
		lastCamera = eye
		if step.Magnitude > 600 then
			step = Vector3.zero -- a teleport, not motion
		end
		cameraVelocity = cameraVelocity:Lerp(step, 1 - math.exp(-10 * dt))
		-- keep the rain a little ahead of where you are going
		local centre = eye + cameraVelocity * 0.35

		local wanted = math.floor(cfg.drops * Weather.rain() ^ 1.1 + 0.5)
		if wanted ~= active then
			local ignore: { Instance } = { camera }
			for _, player in Players:GetPlayers() do
				if player.Character then
					table.insert(ignore, player.Character)
				end
			end
			params.FilterDescendantsInstances = ignore
			for i = active + 1, wanted do
				respawn(drops[i], centre, true)
				drops[i].part.Parent = folder
			end
			for i = wanted + 1, active do
				drops[i].part.Parent = nil
			end
			active = wanted
		end

		local wind = Weather.wind()
		local fall = Vector3.new(wind.X, -cfg.fallSpeed, wind.Z)
		local relative = fall - cameraVelocity
		local streak = math.clamp(relative.Magnitude * cfg.exposure, 0.35, 4.5)
		local resize = math.abs(streak - length) > 0.12
		if resize then
			length = streak
		end
		local facing = CFrame.lookAlong(Vector3.zero, relative.Unit)

		table.clear(moved)
		table.clear(frames)
		for i = 1, active do
			local drop = drops[i]
			local velocity = fall * drop.factor
			local position = drop.position + velocity * dt
			if position.Y <= drop.floor then
				if (position - eye).Magnitude < 40 and Tunnel.shelterAt(position) <= 0.15 then
					local splash = splashes[nextSplash]
					nextSplash = nextSplash % #splashes + 1
					splash.age = 0
					splash.part.CFrame = CFrame.new(position.X, drop.floor + 0.03, position.Z)
						* CFrame.Angles(0, 0, math.pi / 2)
				end
				respawn(drop, centre, false)
				position = drop.position
			else
				local offset = position - centre
				if math.abs(offset.X) > cfg.halfWidth or math.abs(offset.Z) > cfg.halfWidth
					or offset.Y < -cfg.height then
					respawn(drop, centre, true)
					position = drop.position
				else
					drop.position = position
				end
			end
			if resize or drop.part.Size.Z < 0.3 then
				drop.part.Size = Vector3.new(cfg.width, cfg.width, length)
			end
			-- a streak right in front of the eye would be a bar across the view
			-- wind carries drops sideways through the walls: none may show under the tunnel roof
			local hidden = (position - eye).Magnitude < 2.5 or Tunnel.shelterAt(position) > 0.15
			local shown = if hidden then position - Vector3.new(0, 500, 0) else position
			table.insert(moved, drop.part)
			table.insert(frames, facing + shown)
		end
		if #moved > 0 then
			workspace:BulkMoveTo(moved, frames, Enum.BulkMoveMode.FireCFrameChanged)
		end

		for _, splash in splashes do
			if splash.age < SPLASH_LIFE then
				splash.age += dt
				local t = math.clamp(splash.age / SPLASH_LIFE, 0, 1)
				local size = 0.08 + 0.5 * t
				splash.part.Size = Vector3.new(0.03, size, size)
				splash.part.Transparency = 0.65 + 0.35 * t
			end
		end
	end)
end

return Rain
