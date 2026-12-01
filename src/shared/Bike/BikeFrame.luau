--!strict
-- Geometry shared by server and client: the bike frame (ground point midway between the axles),
-- the physics body offset, and posing the visual joints from simulation values.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config.BikeConfig)

local BikeFrame = {}

export type Visual = {
	steer: number, -- rad, positive = right
	forkOffset: number, -- m, front wheel travel above static ride height
	swingOffset: number, -- m, rear wheel travel above static ride height
	wheelF: number, -- rad
	wheelR: number, -- rad
}

-- Bike frame from simulation state (SI units) in world studs.
function BikeFrame.pose(state: any): CFrame
	local s = Config.studsPerMetre
	return CFrame.new(state.x * s, state.y * s, state.z * s)
		* CFrame.Angles(0, state.yaw, 0)
		* CFrame.Angles(state.pitch, 0, 0)
		-- a wheelie turns the whole bike about the rear tyre's contact with the road
		* CFrame.new(0, 0, Config.rig.rearAxle.Z)
		* CFrame.Angles(state.wheelie or 0, 0, 0)
		* CFrame.new(0, 0, -Config.rig.rearAxle.Z)
		* CFrame.Angles(0, 0, -state.lean)
end

function BikeFrame.rootFromFrame(frame: CFrame): CFrame
	return frame * CFrame.new(Config.rig.chassisOffset)
end

function BikeFrame.frameFromRoot(root: BasePart): CFrame
	return root.CFrame * CFrame.new(-Config.rig.chassisOffset)
end

-- Upright version of a frame (keeps position and heading).
function BikeFrame.upright(frame: CFrame): CFrame
	local look = frame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 1e-3 then
		look = Vector3.new(0, 0, -1)
	end
	return CFrame.lookAt(frame.Position, frame.Position + look.Unit)
end

local function joint(root: Instance, name: string): Motor6D?
	local j = root:FindFirstChild(name)
	return if j and j:IsA("Motor6D") then j else nil
end

-- Poses the steering, suspension and wheels. `root` is the model's physics body, which holds the joints.
function BikeFrame.applyVisual(root: BasePart, v: Visual)
	local spec = Config.spec
	local s = Config.studsPerMetre
	local steer = joint(root, "SteerJoint")
	local fork = joint(root, "ForkJoint")
	local front = joint(root, "FrontWheelJoint")
	local swing = joint(root, "SwingJoint")
	local rear = joint(root, "RearWheelJoint")
	if steer then
		steer.Transform = CFrame.Angles(0, -v.steer, 0)
	end
	if fork then
		-- the fork slides along its raked axis, so travel along it is longer than the vertical travel
		fork.Transform = CFrame.new(0, v.forkOffset / math.cos(math.rad(spec.rakeDeg)) * s, 0)
	end
	if front then
		front.Transform = CFrame.Angles(-v.wheelF, 0, 0)
	end
	if swing then
		swing.Transform = CFrame.Angles(-math.asin(math.clamp(v.swingOffset / spec.swingarmLength, -0.5, 0.5)), 0, 0)
	end
	if rear then
		rear.Transform = CFrame.Angles(-v.wheelR, 0, 0)
	end
end

return BikeFrame
