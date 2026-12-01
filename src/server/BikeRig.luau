--!strict
-- Turns an imported bike model (the 16 RLM_* MeshParts) into a rideable rig at runtime, leaving the
-- design-time model untouched:
--   Chassis (invisible physics body, PrimaryPart)
--     ├ body parts (welded)
--     ├ SteerJoint -> SteeringHead ─ ForkJoint -> ForkLowers ─ FrontWheelJoint -> FrontWheel + disc
--     └ SwingJoint -> Swingarm ─ RearWheelJoint -> RearWheel + disc
--     plus rider seat, hand/foot attachments and the "Ride" prompt.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config.BikeConfig)
local BikeFrame = require(ReplicatedStorage.Shared.Bike.BikeFrame)

local BikeRig = {}

export type Rig = {
	model: Model,
	chassis: BasePart,
	seat: Seat,
	prompt: ProximityPrompt,
	antiGravity: VectorForce,
	home: CFrame, -- bike frame where it was placed (upright)
	stand: { BasePart }, -- side stand, shown while parked
}

local BODY = { "Bodywork", "Engine", "Frame", "Glass", "Headlights", "Taillights", "IndicatorL", "IndicatorR", "Dash" }

-- The bike frame recovered from the parts: orientation from their rotation, position from their centres.
local function solveFrame(parts: { [string]: BasePart }): (CFrame, number)
	local reference = parts.RLM_Frame
	local rotation = reference.CFrame.Rotation * CFrame.Angles(0, math.pi, 0)
	local sum, count = Vector3.zero, 0
	for name, centre in Config.rig.partCentres do
		sum += parts[name].Position - rotation:VectorToWorldSpace(centre)
		count += 1
	end
	local frame = CFrame.new(sum / count) * rotation
	local worst = 0
	for name, centre in Config.rig.partCentres do
		worst = math.max(worst, (frame:PointToWorldSpace(centre) - parts[name].Position).Magnitude)
	end
	return frame, worst
end

local function newPart(name: string, size: Vector3, cframe: CFrame, parent: Instance, class: string?): any
	local p = Instance.new((class or "Part") :: any) :: any
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Transparency = 1
	p.CanCollide = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

local function motor(name: string, parent: BasePart, child: BasePart, at: CFrame, holder: BasePart)
	local m = Instance.new("Motor6D")
	m.Name = name
	m.Part0 = parent
	m.Part1 = child
	m.C0 = parent.CFrame:ToObjectSpace(at)
	m.C1 = child.CFrame:ToObjectSpace(at)
	m.Parent = holder
end

local function attachment(name: string, part: BasePart, worldPosition: Vector3): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.Position = part.CFrame:PointToObjectSpace(worldPosition)
	a.Parent = part
	return a
end

function BikeRig.build(model: Model): Rig?
	local parts: { [string]: BasePart } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and Config.rig.partCentres[d.Name] then
			parts[d.Name] = d
		end
	end
	for name in Config.rig.partCentres do
		if not parts[name] then
			warn(`[BikeRig] {model:GetFullName()} is missing part {name}; not rigged`)
			return nil
		end
	end

	local frame, residual = solveFrame(parts)
	if residual > 0.1 or frame.UpVector.Y < 0.99 then
		warn(`[BikeRig] {model.Name} geometry does not match the spec (residual {residual} studs); not rigged`)
		return nil
	end

	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local rig = Config.rig
	local function world(local_: Vector3): Vector3
		return frame:PointToWorldSpace(local_)
	end

	for _, p in parts do
		p.Anchored = false
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
	end

	local chassis = newPart("Chassis", rig.chassisSize, BikeFrame.rootFromFrame(frame), model) :: Part
	chassis.Anchored = true
	chassis.CanCollide = true -- solid while parked
	chassis.RootPriority = 100
	chassis.CustomPhysicalProperties = PhysicalProperties.new(2, 0.3, 0)
	model.PrimaryPart = chassis

	for _, name in BODY do
		weld(chassis, parts["RLM_" .. name])
	end

	local axis = frame:VectorToWorldSpace(rig.steeringAxis).Unit
	local right = frame.RightVector
	local steerFrame = CFrame.fromMatrix(world(rig.steeringPivot), right, axis)
	local forkFrame = CFrame.fromMatrix(world(rig.frontAxle), right, axis)
	local frontFrame = frame.Rotation + world(rig.frontAxle)
	local swingFrame = frame.Rotation + world(rig.swingarmPivot)
	local rearFrame = frame.Rotation + world(rig.rearAxle)

	motor("SteerJoint", chassis, parts.RLM_SteeringHead, steerFrame, chassis)
	motor("ForkJoint", parts.RLM_SteeringHead, parts.RLM_ForkLowers, forkFrame, chassis)
	motor("FrontWheelJoint", parts.RLM_ForkLowers, parts.RLM_FrontWheel, frontFrame, chassis)
	weld(parts.RLM_FrontWheel, parts.RLM_FrontDisc)
	motor("SwingJoint", chassis, parts.RLM_Swingarm, swingFrame, chassis)
	motor("RearWheelJoint", parts.RLM_Swingarm, parts.RLM_RearWheel, rearFrame, chassis)
	weld(parts.RLM_RearWheel, parts.RLM_RearDisc)

	-- rider contact points: hands follow the handlebars, feet stay on the frame
	attachment("GripLeft", parts.RLM_SteeringHead, world(rig.gripLeft))
	attachment("GripRight", parts.RLM_SteeringHead, world(rig.gripRight))
	attachment("PegLeft", chassis, world(rig.pegLeft))
	attachment("PegRight", chassis, world(rig.pegRight))

	local seat = newPart("RiderSeat", Vector3.new(1, 0.2, 1), frame.Rotation + world(rig.seat), model, "Seat") :: Seat
	seat.Massless = true
	seat.CanQuery = false
	weld(chassis, seat)

	local promptAnchor = attachment("PromptPoint", chassis, world(Vector3.new(0, 3, 0.4)))
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RidePrompt"
	prompt.ActionText = "Ride"
	prompt.ObjectText = Config.spec.name
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.MaxActivationDistance = Config.mountDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = promptAnchor

	local lift = Instance.new("Attachment")
	lift.Name = "LiftPoint"
	lift.Parent = chassis
	local antiGravity = Instance.new("VectorForce")
	antiGravity.Name = "AntiGravity" -- the simulation supplies its own gravity
	antiGravity.Attachment0 = lift
	antiGravity.RelativeTo = Enum.ActuatorRelativeTo.World
	antiGravity.ApplyAtCenterOfMass = true
	antiGravity.Enabled = false
	antiGravity.Parent = chassis

	-- side stand: placed so that its foot is on the road once the bike leans onto it
	local standSpec = rig.stand
	local tilt = CFrame.Angles(0, 0, math.rad(standSpec.leanDeg))
	local top = world(standSpec.top)
	local foot = world(tilt:Inverse():PointToWorldSpace(standSpec.foot))
	local function standPart(name: string, size: Vector3, cframe: CFrame): BasePart
		local old = model:FindFirstChild(name)
		if old then
			old:Destroy()
		end
		local p = newPart(name, size, cframe, model) :: Part
		p.Color = Color3.fromRGB(28, 28, 30)
		p.Material = Enum.Material.Metal
		p.Massless = true
		p.CanQuery = false
		weld(chassis, p)
		return p
	end
	local stand = {
		standPart("SideStand", Vector3.new(0.17, 0.17, (foot - top).Magnitude), CFrame.lookAt((top + foot) / 2, foot)),
		standPart("SideStandFoot", Vector3.new(0.5, 0.12, 0.34), frame.Rotation * tilt:Inverse() + foot),
	}

	model:SetAttribute("HomeFrame", frame)
	return {
		model = model,
		chassis = chassis,
		seat = seat,
		prompt = prompt,
		antiGravity = antiGravity,
		home = frame,
		stand = stand,
	}
end

return BikeRig
