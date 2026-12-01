--!strict
-- Procedural "inside the head" motion for the first-person camera: footstep bob and sway, breathing,
-- leaning into turns and strafes, and a dip on landing. Produces an offset that the camera controller
-- applies on top of the default camera each frame (and removes again before the next frame).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config.FirstPersonConfig)

local HeadMotion = {}

local M = Config.headMotion
local phase = 0
local amplitude = 0
local roll = 0
local lastYaw: number? = nil
local clock = 0
local breathPhase = 0
local landPos, landVel = 0, 0
local lastVerticalSpeed = 0

local function approach(current: number, target: number, rate: number, dt: number): number
	return current + (target - current) * (1 - math.exp(-rate * dt))
end

function HeadMotion.reset()
	phase, amplitude, roll, lastYaw, landPos, landVel = 0, 0, 0, nil, 0, 0
end

-- Call when the humanoid lands; the dip scales with how fast it was falling.
function HeadMotion.onLanded()
	local impact = math.clamp(-lastVerticalSpeed / 60, 0, 1)
	landVel -= M.landDip * impact * 12
end

-- sprint: 0..1 how hard you are running; exertion: 0..1 how out of breath you are
function HeadMotion.compute(dt: number, camera: Camera, root: BasePart?, humanoid: Humanoid?, sprint: number,
	exertion: number): CFrame
	if not M.enabled or not root or not humanoid then
		return CFrame.identity
	end
	clock += dt
	local vel = root.AssemblyLinearVelocity
	lastVerticalSpeed = vel.Y
	local horizontal = Vector3.new(vel.X, 0, vel.Z)
	local onGround = humanoid.FloorMaterial ~= Enum.Material.Air

	-- walk cycle
	local target = if onGround then math.clamp(horizontal.Magnitude / M.walkSpeedRef, 0, 1.6) else 0
	amplitude = approach(amplitude, target, M.smoothing * 0.6, dt)
	local run = M.sprint
	local effort = if onGround then sprint else 0
	local stepRate = M.stepFrequency * (0.55 + 0.45 * math.min(amplitude, 1.6)) * (1 + run.cadence * effort)
	phase = (phase + dt * stepRate * math.pi) % (2 * math.pi)
	local s = math.sin(phase)
	local bobY = -M.bobVertical * amplitude * math.abs(s) * (1 + run.bob * effort)
	local bobX = M.bobLateral * amplitude * math.sin(phase * 0.5) * (1 + run.bob * effort)
	local bobRoll = M.bobRoll * amplitude * math.sin(phase * 0.5) * (1 + run.roll * effort)
	local bobPitch = M.bobPitch * amplitude * math.abs(math.cos(phase))

	-- sprinting: each footfall jolts the head, with a ragged shake and a lean into the run
	local footfall = (1 - math.abs(s)) ^ 4
	local ragged = math.clamp(math.noise(clock * 11, 2.7) * 2, -1, 1)
	local ragged2 = math.clamp(math.noise(clock * 9, 8.1) * 2, -1, 1)
	local runPitch = -(run.impactDeg * footfall + run.leanDeg) * effort + ragged * run.shakeDeg * effort
	local runYaw = ragged2 * run.shakeDeg * 0.6 * effort

	-- breathing (always on, strongest when standing still)
	local rate = M.breathRate + (run.hardBreathRate - M.breathRate) * exertion
	breathPhase = (breathPhase + dt * rate * 2 * math.pi) % (2 * math.pi)
	local breath = math.sin(breathPhase)
	local still = 1 - math.clamp(amplitude, 0, 1) * 0.6
	local depth = still * (1 + run.hardBreath * exertion)
	local breathY = M.breathAmplitude * breath * depth
	local breathPitch = M.breathPitch * breath * depth

	-- lean into turns (yaw rate) and strafes (sideways speed)
	local look = camera.CFrame.LookVector
	local yaw = math.atan2(-look.X, -look.Z)
	local yawRate = 0
	if lastYaw then
		local d = yaw - lastYaw
		d = (d + math.pi) % (2 * math.pi) - math.pi
		yawRate = d / math.max(dt, 1e-3)
	end
	lastYaw = yaw
	local sideways = camera.CFrame.RightVector:Dot(horizontal) / M.walkSpeedRef
	local rollTarget = math.clamp(-yawRate * M.turnRoll, -M.turnRollMax, M.turnRollMax) - sideways * M.strafeRoll
	roll = approach(roll, rollTarget, M.smoothing * 0.5, dt)

	-- landing dip: critically damped spring back to 0
	local k, c = 120, 2 * math.sqrt(120)
	landVel += (-k * landPos - c * landVel) * dt
	landPos += landVel * dt

	return CFrame.new(bobX, bobY + breathY + landPos, 0)
		* CFrame.Angles(math.rad(bobPitch + breathPitch + runPitch), math.rad(runYaw), math.rad(bobRoll + roll))
end

return HeadMotion
