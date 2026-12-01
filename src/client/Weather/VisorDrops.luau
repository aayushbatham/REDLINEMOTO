--!strict
-- Rain on the helmet visor, in first person. Drops hit the glass and cling to it; gravity pulls the big
-- ones down, and the airflow at speed shears them off up and outward from the middle, sideways with a
-- crosswind. Moving drops leave trails and swallow the ones they run into.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.WeatherConfig)
local Weather = require(script.Parent.Weather)
local Tunnel = require(script.Parent.Parent.World.Tunnel)

local VisorDrops = {}

-- the helmet opening, as fractions of the screen at REFERENCE_FOV (it shrinks as the view widens)
local CENTRE = Vector2.new(0.5, 0.52)
local RADIUS = Vector2.new(0.455, 0.36)
local REFERENCE_FOV = 72

type Drop = {
	frame: Frame,
	position: Vector2,
	velocity: Vector2,
	radius: number,
	grip: number,
	age: number,
	moving: boolean,
	trailWait: number,
}

type Trail = { frame: Frame, age: number }

local TRAIL_LIFE = 0.9

local function circle(parent: Instance, transparency: number): Frame
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.BackgroundColor3 = Color3.fromRGB(206, 222, 240)
	frame.BackgroundTransparency = transparency
	frame.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = frame
	frame.Visible = false
	frame.Parent = parent
	return frame
end

-- a drop: clear body, dark rim where it bends the light away, a bright spot where it catches the sky
local function dropFrame(parent: Instance): Frame
	local frame = circle(parent, 0.8)
	local rim = Instance.new("UIStroke")
	rim.Color = Color3.fromRGB(18, 24, 34)
	rim.Transparency = 0.6
	rim.Thickness = 1.2
	rim.Parent = frame
	local shade = Instance.new("UIGradient")
	shade.Rotation = 90
	shade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.55, 0.75), NumberSequenceKeypoint.new(1, 0),
	})
	shade.Parent = frame
	local glint = circle(frame, 0.2)
	glint.BackgroundColor3 = Color3.new(1, 1, 1)
	glint.Position = UDim2.fromScale(0.34, 0.28)
	glint.Size = UDim2.fromScale(0.24, 0.2)
	glint.Visible = true
	return frame
end

-- wearing: whether the helmet is around your eyes; airspeed: your speed through the air in m/s
function VisorDrops.start(wearing: () -> boolean, airflow: () -> Vector3)
	local cfg = Config.visor
	local gui = Instance.new("ScreenGui")
	gui.Name = "RedlineVisor"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.DisplayOrder = -50
	gui.Enabled = false
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local rng = Random.new()
	local camera = workspace.CurrentCamera
	local drops: { Drop } = {}
	local spare: { Frame } = {}
	local trails: { Trail } = {}
	for i = 1, 160 do
		trails[i] = { frame = circle(gui, 0.85), age = TRAIL_LIFE }
	end
	local nextTrail = 1
	local pending = 0

	local function remove(index: number)
		local drop = drops[index]
		drop.frame.Visible = false
		table.insert(spare, drop.frame)
		drops[index] = drops[#drops]
		drops[#drops] = nil
	end

	local function inside(position: Vector2, view: Vector2): boolean
		local size = math.tan(math.rad(REFERENCE_FOV) / 2) / math.tan(math.rad(camera.FieldOfView) / 2)
		local x = (position.X / view.X - CENTRE.X) / (RADIUS.X * size)
		local y = (position.Y / view.Y - CENTRE.Y) / (RADIUS.Y * size)
		-- the opening is closer to a rounded rectangle than an ellipse
		return x ^ 4 + y ^ 4 <= 1
	end

	RunService.RenderStepped:Connect(function(dt)
		dt = math.min(dt, 1 / 20)
		local worn = wearing()
		local rain = Weather.rain() * (1 - Tunnel.shelter()) -- nothing new lands under the roof
		if not worn then
			if gui.Enabled then
				gui.Enabled = false
				while #drops > 0 do
					remove(#drops)
				end
			end
			return
		end
		gui.Enabled = true
		local view = camera.ViewportSize
		local scale = view.Y / 750

		-- airflow in camera space: x to the right, z negative = coming at your face
		local flow = camera.CFrame:VectorToObjectSpace(airflow())
		local head = math.max(0, flow.Z) -- m/s of air meeting the visor
		local side = flow.X

		pending += dt * rain * cfg.perSecond * (1 + head * cfg.speedBonus)
		while pending >= 1 do
			pending -= 1
			if #drops < cfg.maxDrops then
				local position = Vector2.new(rng:NextNumber(0.04, 0.96) * view.X, rng:NextNumber(0.13, 0.87) * view.Y)
				if inside(position, view) then
					local radius = (2.2 + rng:NextNumber() ^ 3 * 8) * scale
					local frame = table.remove(spare) or dropFrame(gui)
					frame.Visible = true
					table.insert(drops, {
						frame = frame, position = position, velocity = Vector2.zero, radius = radius,
						grip = rng:NextNumber(0.7, 1.35), age = 0, moving = false, trailWait = 0,
					})
				end
			end
		end

		-- air rushes up and out from a point just below the middle of the glass
		local stagnation = Vector2.new(view.X * 0.5, view.Y * 0.68)
		local index = 1
		while index <= #drops do
			local drop = drops[index]
			drop.age += dt
			local out = drop.position - stagnation
			local direction = if out.Magnitude > 1 then out.Unit else Vector2.new(0, -1)
			local push = direction * (cfg.airPush * head * head * (0.35 + out.Magnitude / view.Y))
				+ Vector2.new(side * math.abs(side) * cfg.airPush * 1.6, 0)
			local force = Vector2.new(0, cfg.gravity) + push * scale
			local size = drop.radius / (6 * scale)
			-- big drops break loose first
			if not drop.moving and force.Magnitude * size * size > cfg.adhesion * 2.1 * drop.grip then
				drop.moving = true
			end
			if drop.moving then
				local jitter = Vector2.new(math.noise(drop.age * 7, drop.grip * 13), 0) * 220 * scale
				drop.velocity += (force * math.clamp(size, 0.35, 1.6) + jitter - drop.velocity * cfg.drag) * dt
				drop.position += drop.velocity * dt
				drop.trailWait -= dt
				if drop.trailWait <= 0 then
					drop.trailWait = 0.028
					local trail = trails[nextTrail]
					nextTrail = nextTrail % #trails + 1
					trail.age = 0
					local width = drop.radius * 0.9
					trail.frame.Position = UDim2.fromOffset(drop.position.X, drop.position.Y)
					trail.frame.Size = UDim2.fromOffset(width, width)
					drop.radius *= 0.992 -- water left behind
				end
				if drop.velocity.Magnitude < 12 * scale and force.Magnitude * size * size < cfg.adhesion * drop.grip then
					drop.moving = false
					drop.velocity = Vector2.zero
				end
				-- run into others and take their water
				for j = #drops, 1, -1 do
					local other = drops[j]
					if other ~= drop and (other.position - drop.position).Magnitude < (other.radius + drop.radius) * 0.8
						and other.radius <= drop.radius then
						drop.radius = math.min(math.sqrt(drop.radius ^ 2 + other.radius ^ 2), 15 * scale)
						remove(j)
						if drops[index] ~= drop then
							index = table.find(drops, drop) or index
						end
					end
				end
			else
				drop.radius -= dt * (if rain > 0.05 then 0.04 else 0.3) * scale
			end

			if not inside(drop.position, view) or drop.radius < 1.4 * scale or (not drop.moving and drop.age > cfg.life) then
				remove(index)
			else
				local speed = drop.velocity.Magnitude
				local stretch = 1 + math.clamp(speed / (260 * scale), 0, 1.8)
				local d = drop.radius * 2
				drop.frame.Position = UDim2.fromOffset(drop.position.X, drop.position.Y)
				drop.frame.Size = UDim2.fromOffset(d / math.sqrt(stretch), d * stretch)
				drop.frame.Rotation = if speed > 5 then math.deg(math.atan2(-drop.velocity.X, drop.velocity.Y)) else 0
				index += 1
			end
		end

		for _, trail in trails do
			if trail.age < TRAIL_LIFE then
				trail.age += dt
				trail.frame.Visible = trail.age < TRAIL_LIFE
				trail.frame.BackgroundTransparency = 0.82 + 0.18 * math.clamp(trail.age / TRAIL_LIFE, 0, 1)
			end
		end
	end)
end

return VisorDrops
