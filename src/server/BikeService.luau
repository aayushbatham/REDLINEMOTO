--!strict
-- Server side of riding: rigs every tagged bike, seats riders, hands the physics body to the rider's
-- client, parks it again on dismount, relays visual telemetry and applies basic sanity checks.
--
-- Bike model attributes (read by every client): RiderUserId, Steer, ForkOffset, SwingOffset, Speed,
-- Lean, Rpm, Gear, Crashed, Load, Throttle, LimitCount, Engine, Crank, Tuck.  Character attributes: Riding, RidingSpeed.

local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config.BikeConfig)
local BikeFrame = require(ReplicatedStorage.Shared.Bike.BikeFrame)
local BikeRig = require(script.Parent.BikeRig)

local BikeService = {}

local RIDER_GROUP = "RedlineRider"
local MAX_SPEED = 110 -- m/s; anything faster is not this motorcycle

type Ride = {
	rig: BikeRig.Rig,
	player: Player,
	character: Model,
	saved: { [BasePart]: { massless: boolean, group: string } },
	connections: { RBXScriptConnection },
	lastPosition: Vector3,
	lastCheck: number,
	offences: number,
}

local rigs: { [Model]: BikeRig.Rig } = {}
local rides: { [Player]: Ride } = {}

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local action = remotes:WaitForChild("BikeAction") :: RemoteEvent
local telemetry = remotes:WaitForChild("BikeState") :: UnreliableRemoteEvent

local STATE_ATTRIBUTES = {
	"Steer", "ForkOffset", "SwingOffset", "Speed", "Lean", "Rpm", "Gear", "Crashed", "Load", "Throttle", "LimitCount",
	"Engine", "Crank", "Tuck",
}

local function rideOf(rig: BikeRig.Rig): Ride?
	for _, ride in rides do
		if ride.rig == rig then
			return ride
		end
	end
	return nil
end

local function groundBelow(position: Vector3, ignore: { Instance }): number?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	local hit = workspace:Raycast(position + Vector3.new(0, 5, 0), Vector3.new(0, -60, 0), params)
	return if hit then hit.Position.Y else nil
end

local function showStand(rig: BikeRig.Rig, shown: boolean)
	for _, part in rig.stand do
		part.Transparency = if shown then 0 else 1
	end
end

-- `frame` is upright; the parked bike leans from it onto its side stand
local function park(rig: BikeRig.Rig, frame: CFrame)
	rig.antiGravity.Enabled = false
	rig.chassis.Anchored = true
	rig.chassis.CFrame = BikeFrame.rootFromFrame(frame * CFrame.Angles(0, 0, math.rad(Config.rig.stand.leanDeg)))
	showStand(rig, true)
	rig.chassis.CanCollide = true
	rig.model:SetAttribute("RiderUserId", nil)
	for _, name in STATE_ATTRIBUTES do
		rig.model:SetAttribute(name, nil)
	end
	rig.prompt.Enabled = true
end

function BikeService.dismount(player: Player, toHome: boolean?)
	local ride = rides[player]
	if not ride then
		return
	end
	rides[player] = nil
	for _, c in ride.connections do
		c:Disconnect()
	end
	local rig, character = ride.rig, ride.character

	local frame = BikeFrame.upright(BikeFrame.frameFromRoot(rig.chassis))
	local ground = groundBelow(frame.Position, { rig.model, character })
	if toHome or not ground then
		frame = rig.home
	else
		frame = frame.Rotation + Vector3.new(frame.Position.X, ground, frame.Position.Z)
	end

	local weld = rig.seat:FindFirstChild("SeatWeld")
	if weld then
		weld:Destroy()
	end
	park(rig, frame)

	local stand: CFrame? = nil
	if character.Parent then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local root = character:FindFirstChild("HumanoidRootPart")
		for part, state in ride.saved do
			if part.Parent then
				part.Massless = state.massless
				part.CollisionGroup = state.group
			end
		end
		character:SetAttribute("Riding", nil)
		character:SetAttribute("RidingSpeed", nil)
		if humanoid and root and root:IsA("BasePart") and humanoid.Health > 0 then
			humanoid.Sit = false
			local height = humanoid.HipHeight + root.Size.Y / 2 + 0.2
			root.AssemblyLinearVelocity = Vector3.zero
			stand = frame * CFrame.new(-3, height, 0.5)
			character:PivotTo(stand :: CFrame)
		end
	end
	-- the rider's client owns the character, so it also moves itself beside the bike
	action:FireClient(player, "dismounted", rig.model, stand)
end

local function seatRider(rig: BikeRig.Rig, character: Model, humanoid: Humanoid): boolean
	rig.seat:Sit(humanoid)
	local weld = rig.seat:WaitForChild("SeatWeld", 2)
	local root = character:FindFirstChild("HumanoidRootPart")
	local pelvis = character:FindFirstChild("LowerTorso")
	if not (weld and weld:IsA("Weld") and root and root:IsA("BasePart")) then
		return false
	end
	-- Rest this avatar's hips just above the seat (measured at the hip joints, so bulky or skirted
	-- torso meshes don't lift the rider), torso leaning toward the bars.
	local hip = Vector3.new(0, -root.Size.Y / 2, 0)
	local thigh = 0.35
	local upperLeg = character:FindFirstChild("LeftUpperLeg")
	if pelvis and pelvis:IsA("BasePart") then
		local a = root:FindFirstChild("RootRigAttachment")
		local b = pelvis:FindFirstChild("RootRigAttachment")
		local c = pelvis:FindFirstChild("LeftHipRigAttachment")
		if a and b and c and a:IsA("Attachment") and b:IsA("Attachment") and c:IsA("Attachment") then
			hip = (a.CFrame * b.CFrame:Inverse() * c.CFrame).Position
		end
	end
	if upperLeg and upperLeg:IsA("BasePart") then
		thigh = math.min(upperLeg.Size.Z * 0.4, 0.5)
	end
	local lean = CFrame.Angles(-math.rad(Config.rig.torsoLeanDeg), 0, 0)
	weld.C0 = CFrame.new(0, thigh, 0) * lean * CFrame.new(0, -hip.Y, -hip.Z)
	weld.C1 = CFrame.identity
	return true
end

function BikeService.mount(player: Player, rig: BikeRig.Rig)
	if rides[player] or rideOf(rig) then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (character and humanoid and humanoid.Health > 0 and humanoid.RigType == Enum.HumanoidRigType.R15) then
		return
	end
	if not (root and root:IsA("BasePart"))
		or (root.Position - rig.chassis.Position).Magnitude > Config.mountDistance + 6 then
		return
	end

	local ride: Ride = {
		rig = rig,
		player = player,
		character = character,
		saved = {},
		connections = {},
		lastPosition = rig.chassis.Position,
		lastCheck = os.clock(),
		offences = 0,
	}
	rides[player] = ride
	rig.prompt.Enabled = false
	-- stood upright off the stand; taken before the rider is attached
	local parked = BikeFrame.upright(BikeFrame.frameFromRoot(rig.chassis))
	showStand(rig, false)

	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			ride.saved[d] = { massless = d.Massless, group = d.CollisionGroup }
			d.Massless = true
			d.CollisionGroup = RIDER_GROUP
		end
	end
	rig.chassis.CanCollide = false
	if not seatRider(rig, character, humanoid) then
		warn("[BikeService] could not seat " .. player.Name)
		BikeService.dismount(player)
		return
	end

	rig.chassis.CFrame = BikeFrame.rootFromFrame(parked)
	rig.chassis.Anchored = false
	rig.antiGravity.Force = Vector3.new(0, rig.chassis.AssemblyMass * workspace.Gravity, 0)
	rig.antiGravity.Enabled = true
	rig.chassis:SetNetworkOwner(player)

	rig.model:SetAttribute("RiderUserId", player.UserId)
	character:SetAttribute("Riding", true)
	character:SetAttribute("RidingSpeed", 0)

	table.insert(ride.connections, humanoid.Died:Connect(function()
		BikeService.dismount(player)
	end))
	table.insert(ride.connections, rig.seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		if rig.seat.Occupant ~= humanoid then
			BikeService.dismount(player)
		end
	end))
	table.insert(ride.connections, character.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			BikeService.dismount(player)
		end
	end))
	action:FireClient(player, "mounted", rig.model, parked)
end

local function number(value: any, limit: number): number?
	if typeof(value) ~= "number" or value ~= value or math.abs(value) > limit then
		return nil
	end
	return value
end

local function onTelemetry(player: Player, steer: any, fork: any, swing: any, speed: any, lean: any, rpm: any,
	gear: any, crashed: any, load: any, throttle: any, limitCount: any,
	engine: any, crank: any, tuck: any)
	local ride = rides[player]
	if not ride then
		return
	end
	local values = {
		Steer = number(steer, 1.2),
		ForkOffset = number(fork, 0.5),
		SwingOffset = number(swing, 0.5),
		Speed = number(speed, MAX_SPEED),
		Lean = number(lean, 1.6),
		Rpm = number(rpm, 20000),
		Gear = number(gear, 8),
		Load = number(load, 1),
		Throttle = number(throttle, 1),
		LimitCount = number(limitCount, 1e7),
		Engine = number(engine, 2),
		Crank = number(crank, 10),
		Tuck = number(tuck, 1),
	}
	for name, value in values do
		ride.rig.model:SetAttribute(name, value)
	end
	ride.rig.model:SetAttribute("Crashed", crashed == true)
	if values.Speed then
		ride.character:SetAttribute("RidingSpeed", math.abs(values.Speed))
	end
end

local function sanityCheck()
	while true do
		task.wait(1)
		for player, ride in rides do
			local now = os.clock()
			local position = ride.rig.chassis.Position
			local speed = (position - ride.lastPosition).Magnitude / math.max(now - ride.lastCheck, 0.1)
				/ Config.studsPerMetre
			ride.lastPosition, ride.lastCheck = position, now
			-- one fast sample can be a replication catch-up after lag; only sustained speeding counts
			ride.offences = if speed > MAX_SPEED * 1.5 then ride.offences + 1 else 0
			if ride.offences >= 3 or position.Y < -200 then
				warn(`[BikeService] reset {player.Name}'s bike (speed {math.floor(speed)} m/s, height {position.Y})`)
				BikeService.dismount(player, true)
			end
		end
	end
end

local function register(instance: Instance)
	if not instance:IsA("Model") or rigs[instance] or not instance:IsDescendantOf(workspace) then
		return
	end
	local rig = BikeRig.build(instance)
	if not rig then
		return
	end
	rigs[instance] = rig
	park(rig, rig.home) -- on its side stand
	rig.prompt.Triggered:Connect(function(player)
		BikeService.mount(player, rig)
	end)
	print(`[BikeService] rigged {instance.Name}`)
end

function BikeService.start()
	PhysicsService:RegisterCollisionGroup(RIDER_GROUP)
	PhysicsService:CollisionGroupSetCollidable(RIDER_GROUP, "Default", false)
	PhysicsService:CollisionGroupSetCollidable(RIDER_GROUP, RIDER_GROUP, false)

	for _, instance in CollectionService:GetTagged(Config.tag) do
		register(instance)
	end
	CollectionService:GetInstanceAddedSignal(Config.tag):Connect(register)

	action.OnServerEvent:Connect(function(player, name)
		if name == "fell" then
			BikeService.dismount(player, true) -- fell out of the world: back to where it was parked
		elseif name == "dismount" then
			local ride = rides[player]
			if ride and (ride.character:GetAttribute("RidingSpeed") or 0) < 3 then
				BikeService.dismount(player)
			end
		end
	end)
	telemetry.OnServerEvent:Connect(onTelemetry)
	Players.PlayerRemoving:Connect(function(player)
		BikeService.dismount(player)
	end)
	task.spawn(sanityCheck)
end

return BikeService
