--!strict
-- Rider controls while mounted. Keys are captured above the character controls (so Space doesn't jump),
-- digital keys are ramped like a real wrist, and gamepad triggers / stick are analog.

local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Keybinds = require(ReplicatedStorage.Shared.Config.Keybinds)

local BikeInput = {}

local ACTION = "RedlineRide"
local PRIORITY = 3000

local held: { [string]: { [Enum.KeyCode]: boolean } } = {}
local pressed: { [string]: boolean } = {} -- edges, consumed once
local throttle, brake, rear, steer = 0, 0, 0, 0

local function isHeld(name: string): boolean
	local keys = held[name]
	return keys ~= nil and next(keys) ~= nil
end

local function ramp(current: number, target: number, up: number, down: number, dt: number): number
	local rate = if math.abs(target) > math.abs(current) and current * target >= 0 then up else down
	return current + math.clamp(target - current, -rate * dt, rate * dt)
end

function BikeInput.bind()
	table.clear(held)
	table.clear(pressed)
	throttle, brake, rear, steer = 0, 0, 0, 0
	for name, keys in Keybinds.ride do
		if typeof(keys) ~= "table" then
			continue
		end
		ContextActionService:BindActionAtPriority(ACTION .. name, function(_, state, object)
			local key = object.KeyCode
			held[name] = held[name] or {}
			if state == Enum.UserInputState.Begin then
				held[name][key] = true
				pressed[name] = true
			else
				held[name][key] = nil
			end
			return Enum.ContextActionResult.Sink
		end, false, PRIORITY, table.unpack(keys :: any))
	end
end

function BikeInput.unbind()
	for name, keys in Keybinds.ride do
		if typeof(keys) == "table" then
			ContextActionService:UnbindAction(ACTION .. name)
		end
	end
	table.clear(held)
	table.clear(pressed)
end

function BikeInput.held(name: string): boolean
	return isHeld(name)
end

-- True once per key press.
function BikeInput.consume(name: string): boolean
	local was = pressed[name] == true
	pressed[name] = nil
	return was
end

function BikeInput.read(dt: number): (number, number, number, number)
	local gpThrottle, gpBrake, gpSteer = 0, 0, 0
	if UserInputService.GamepadEnabled then
		for _, object in UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1) do
			if object.KeyCode == Keybinds.ride.throttleAnalog then
				gpThrottle = object.Position.Z
			elseif object.KeyCode == Keybinds.ride.brakeAnalog then
				gpBrake = object.Position.Z
			elseif object.KeyCode == Enum.KeyCode.Thumbstick1 then
				local x = object.Position.X
				if math.abs(x) > 0.12 then
					gpSteer = math.sign(x) * ((math.abs(x) - 0.12) / 0.88) ^ 1.6
				end
			end
		end
	end

	throttle = ramp(throttle, if isHeld("throttle") then 1 else 0, 2.8, 7, dt)
	brake = ramp(brake, if isHeld("brake") then 1 else 0, 4, 9, dt)
	rear = ramp(rear, if isHeld("rearBrake") then 1 else 0, 6, 10, dt)
	local target = (if isHeld("steerRight") then 1 else 0) - (if isHeld("steerLeft") then 1 else 0)
	steer = ramp(steer, target, 2.4, 4.5, dt)

	local s = if gpSteer ~= 0 then gpSteer else steer
	return math.max(throttle, gpThrottle), math.max(brake, gpBrake), rear, math.clamp(s, -1, 1)
end

return BikeInput
