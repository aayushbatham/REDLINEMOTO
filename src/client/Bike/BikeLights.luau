--!strict
-- Headlight and tail light of every ridden bike with its engine running. Roblox lights reach 60 studs,
-- so a second beam is placed up the road to carry the headlight further.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.BikeConfig)
local BikeController = require(script.Parent.BikeController)
local Weather = require(script.Parent.Parent.Weather.Weather)
local Tunnel = require(script.Parent.Parent.World.Tunnel)

local BikeLights = {}

type Lamps = { near: SpotLight, far: SpotLight, tail: SpotLight, anchor: Attachment }

local lamps: { [BasePart]: Lamps } = {}

local function attach(chassis: BasePart, name: string, position: Vector3, pitchDeg: number): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	-- positions are in the bike frame
	a.CFrame = CFrame.new(position - Config.rig.chassisOffset) * CFrame.Angles(math.rad(pitchDeg), 0, 0)
	a.Parent = chassis
	return a
end

local function spot(parent: Attachment, angle: number, shadows: boolean): SpotLight
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Front
	light.Angle = angle
	light.Range = 60
	light.Color = Color3.fromRGB(255, 244, 222)
	light.Shadows = shadows
	light.Enabled = false
	light.Parent = parent
	return light
end

local function create(chassis: BasePart): Lamps
	local near = attach(chassis, "RedlineHeadlight", Vector3.new(0, 3.1, -3.4), -9)
	local far = attach(chassis, "RedlineHighBeam", Vector3.new(0, 6, -42), -11)
	local back = attach(chassis, "RedlineTailLight", Vector3.new(0, 3.1, 3.1), 0)
	-- aimed backwards only, so the red does not spill over the rider
	local tail = Instance.new("SpotLight")
	tail.Face = Enum.NormalId.Back
	tail.Angle = 120
	tail.Color = Color3.fromRGB(255, 20, 12)
	tail.Range = 12
	tail.Enabled = false
	tail.Parent = back
	-- no shadows: the bike's own bodywork would block the beam
	return { near = spot(near, 90, false), far = spot(far, 80, false), tail = tail, anchor = near }
end

function BikeLights.start()
	RunService.Heartbeat:Connect(function()
		local session = BikeController.session()
		local darkness = math.clamp(math.max(Weather.night(), (Weather.look().dim or 0) * 0.75), 0, 1)
		for _, model in CollectionService:GetTagged(Config.tag) do
			local chassis = model:FindFirstChild("Chassis")
			if not (chassis and chassis:IsA("BasePart")) then
				continue
			end
			local set = lamps[chassis]
			if not set or set.anchor.Parent ~= chassis then
				set = create(chassis)
				lamps[chassis] = set
			end
			local s = set :: Lamps
			local gloom = math.max(darkness, 0.6 * Tunnel.shelterAt(chassis.Position))
			local running: boolean
			if session and session.model == model then
				running = session.state.engine == "running"
			else
				running = model:GetAttribute("RiderUserId") ~= nil and model:GetAttribute("Engine") == 2
			end
			s.near.Enabled = running
			s.far.Enabled = running and gloom > 0.15
			s.tail.Enabled = running
			s.near.Brightness = 2 + 16 * gloom
			s.far.Brightness = 14 * gloom
			s.tail.Brightness = 0.4 + 2 * gloom
		end
	end)
end

return BikeLights
