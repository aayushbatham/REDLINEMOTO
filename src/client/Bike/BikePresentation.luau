--!strict
-- What every client shows for every ridden bike:
--   * other riders' bikes: steering, suspension and spinning wheels from the replicated attributes
--   * every rider (including you): hands on the bars, feet on the pegs, left foot down when stopped
-- Arms use IKControls and legs the solver in RiderLegs, so any R15 avatar works without animations.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.BikeConfig)
local BikeFrame = require(ReplicatedStorage.Shared.Bike.BikeFrame)
local BikeController = require(script.Parent.BikeController)
local RiderLegs = require(script.Parent.RiderLegs)

local BikePresentation = {}

-- One arm: IKControl on physics-jointed avatars settles short of its target, so the remaining error is
-- fed back into the target until the hand sits on the grip.
type Arm = {
	ik: IKControl,
	hand: BasePart,
	grip: Attachment,
	target: Attachment,
	correction: Vector3,
}

type Foot = {
	leg: RiderLegs.Leg,
	foot: BasePart,
	peg: Attachment,
}

type Rider = {
	character: Model,
	arms: { Arm },
	feet: { Foot },
	created: { Instance },
	footDown: number,
	seatWeld: Weld?,
	seatBase: CFrame, -- the weld as the server made it (sitting up)
}

type Bike = {
	rider: Rider?,
	steer: number,
	fork: number,
	swing: number,
	wheelF: number,
	wheelR: number,
}

local bikes: { [Model]: Bike } = {}

local function removeRider(bike: Bike)
	local rider = bike.rider
	if not rider then
		return
	end
	bike.rider = nil
	for _, instance in rider.created do
		instance:Destroy()
	end
	for _, foot in rider.feet do
		RiderLegs.reset(foot.leg)
	end
end

local function findAttachment(model: Model, name: string): Attachment?
	local found = model:FindFirstChild(name, true)
	return if found and found:IsA("Attachment") then found else nil
end

local function addRider(model: Model, character: Model): Rider?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end
	local rider: Rider = { character = character, arms = {}, feet = {}, created = {}, footDown = 0, seatWeld = nil,
		seatBase = CFrame.identity }
	for _, side in { "Left", "Right" } do
		local upper = character:FindFirstChild(side .. "UpperArm")
		local hand = character:FindFirstChild(side .. "Hand")
		local grip = findAttachment(model, "Grip" .. side)
		if upper and hand and hand:IsA("BasePart") and grip and grip.Parent then
			local target = Instance.new("Attachment")
			target.Name = "RiderTarget" .. side .. "Hand"
			target.CFrame = grip.CFrame
			target.Parent = grip.Parent
			local ik = Instance.new("IKControl")
			ik.Name = "RedlineRider_" .. side .. "Hand"
			ik.Type = Enum.IKControlType.Position
			ik.ChainRoot = upper
			ik.EndEffector = hand
			ik.Target = target
			ik.Priority = 0 -- the helmet animation overrides the arms
			ik.SmoothTime = 0
			ik.Parent = humanoid
			table.insert(rider.created, target)
			table.insert(rider.created, ik)
			table.insert(rider.arms, { ik = ik, hand = hand, grip = grip, target = target, correction = Vector3.zero })
		end
		local foot = character:FindFirstChild(side .. "Foot")
		local peg = findAttachment(model, "Peg" .. side)
		local leg = RiderLegs.new(character, side :: any)
		if leg and foot and foot:IsA("BasePart") and peg then
			table.insert(rider.feet, { leg = leg, foot = foot, peg = peg })
		end
	end
	return rider
end

-- lean the torso further forward about the hips when the rider ducks
local function updateTuck(model: Model, rider: Rider, tuck: number)
	local seat = model:FindFirstChild("RiderSeat")
	local weld = seat and seat:FindFirstChild("SeatWeld")
	if not (weld and weld:IsA("Weld")) then
		return
	end
	if rider.seatWeld ~= weld then
		rider.seatWeld, rider.seatBase = weld, weld.C0
	end
	local hips = CFrame.new(0, 0.4, 0)
	local lean = CFrame.Angles(-math.rad(Config.rig.tuckLeanDeg * tuck), 0, 0)
	weld.C0 = hips * lean * hips:Inverse() * rider.seatBase
end

local function updateArms(rider: Rider)
	local helmetBusy = rider.character:GetAttribute("HelmetAnim") ~= nil
	for _, arm in rider.arms do
		local part = arm.grip.Parent :: BasePart
		local goal = arm.grip.WorldPosition
		arm.ik.Enabled = not helmetBusy
		if arm.ik.Enabled then
			local error = part.CFrame:VectorToObjectSpace(arm.hand.Position - goal)
			local correction = arm.correction - error * 0.3
			if correction.Magnitude > 1.8 then
				correction = correction.Unit * 1.8
			end
			arm.correction = correction
		end
		arm.target.Position = part.CFrame:PointToObjectSpace(goal) + arm.correction
	end
end

local function updateFeet(model: Model, chassis: BasePart, rider: Rider, speed: number, dt: number)
	local wantFoot = if math.abs(speed) < 0.8 and model:GetAttribute("Crashed") ~= true then 1 else 0
	rider.footDown += math.clamp(wantFoot - rider.footDown, -3 * dt, 3 * dt)
	local frame = BikeFrame.frameFromRoot(chassis)
	for _, foot in rider.feet do
		-- the ankle sits above the sole
		local lift = frame.UpVector * (foot.foot.Size.Y * 0.5)
		local goal = foot.peg.WorldPosition + lift
		local toe = 0
		if foot.leg.side < 0 and rider.footDown > 0 then
			toe = math.rad(35) * rider.footDown -- sport bikes are tall: riders hold them on tiptoe
			-- left foot on the road beside the bike
			local down = BikeFrame.upright(frame):PointToWorldSpace(Config.rig.footDown) + lift
			goal = goal:Lerp(down, rider.footDown)
		end
		RiderLegs.solve(foot.leg, frame, goal, toe)
	end
end

local function speedOf(model: Model): number
	local own = BikeController.session()
	if own and own.model == model then
		return own.state.speed
	end
	return model:GetAttribute("Speed") or 0
end

local function update(dt: number)
	local own = BikeController.session()
	for _, instance in CollectionService:GetTagged(Config.tag) do
		if not instance:IsA("Model") then
			continue
		end
		local chassis = instance:FindFirstChild("Chassis")
		if not (chassis and chassis:IsA("BasePart")) then
			continue
		end
		local bike = bikes[instance]
		if not bike then
			bike = { rider = nil, steer = 0, fork = 0, swing = 0, wheelF = 0, wheelR = 0 }
			bikes[instance] = bike
		end
		local b = bike :: Bike

		local userId = instance:GetAttribute("RiderUserId")
		local rider = if typeof(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
		local character = rider and rider.Character
		if b.rider and b.rider.character ~= character then
			removeRider(b)
		end
		local isOwn = own ~= nil and own.model == instance
		local speed = speedOf(instance)

		if not isOwn then
			local blend = math.min(1, dt * 12)
			-- a parked bike rests with the bars turned toward the side stand
			local resting = if userId == nil then math.rad(Config.rig.stand.steerDeg) else 0
			b.steer += ((instance:GetAttribute("Steer") or resting) - b.steer) * blend
			b.fork += ((instance:GetAttribute("ForkOffset") or 0) - b.fork) * blend
			b.swing += ((instance:GetAttribute("SwingOffset") or 0) - b.swing) * blend
			b.wheelF = (b.wheelF + speed / Config.spec.frontWheelRadius * dt) % (2 * math.pi)
			b.wheelR = (b.wheelR + speed / Config.spec.rearWheelRadius * dt) % (2 * math.pi)
			BikeFrame.applyVisual(chassis, {
				steer = b.steer, forkOffset = b.fork, swingOffset = b.swing, wheelF = b.wheelF, wheelR = b.wheelR,
			})
		end

		if character then
			if not b.rider then
				b.rider = addRider(instance, character)
			end
			if b.rider then
				local tuck: number = if isOwn and own then own.state.tuck else instance:GetAttribute("Tuck") or 0
				updateTuck(instance, b.rider, tuck)
				updateArms(b.rider)
			end
		end
	end
end

-- Leg joints are written after the animator has run, so seated animations don't override them.
local function poseLegs(dt: number)
	for model, bike in bikes do
		local chassis = model:FindFirstChild("Chassis")
		if bike.rider and chassis and chassis:IsA("BasePart") then
			updateFeet(model, chassis, bike.rider, speedOf(model), dt)
		end
	end
end

function BikePresentation.start()
	RunService.PreAnimation:Connect(update)
	RunService.PreSimulation:Connect(poseLegs)
end

return BikePresentation
