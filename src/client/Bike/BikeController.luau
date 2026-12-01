--!strict
-- Runs the local rider's motorcycle: reads controls, steps the dynamics, resolves the world, writes the
-- physics body this client owns, poses the bike and reports its visual state to the server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.BikeConfig)
local BikeDynamics = require(ReplicatedStorage.Shared.Bike.BikeDynamics)
local BikeFrame = require(ReplicatedStorage.Shared.Bike.BikeFrame)
local BikeInput = require(script.Parent.BikeInput)
local BikeWorld = require(script.Parent.BikeWorld)
local Weather = require(script.Parent.Parent.Weather.Weather)
local Tunnel = require(script.Parent.Parent.World.Tunnel)
local WeatherConfig = require(ReplicatedStorage.Shared.Config.WeatherConfig)

local BikeController = {}

export type Session = {
	model: Model,
	chassis: BasePart,
	state: any,
	params: RaycastParams,
	paramsAge: number,
	telemetryAge: number,
	connection: RBXScriptConnection?,
	throttle: number,
}

local S = Config.studsPerMetre
local spec = Config.spec
local player = Players.LocalPlayer
local rng = Random.new()
local session: Session? = nil
local started = Instance.new("BindableEvent")
local stopped = Instance.new("BindableEvent")
BikeController.Started = started.Event
BikeController.Stopped = stopped.Event

function BikeController.session(): Session?
	return session
end

local function visualOf(state: any): BikeFrame.Visual
	local sagF, sagR = BikeDynamics.staticSag(spec)
	return {
		steer = state.steer,
		forkOffset = state.compF - sagF,
		swingOffset = state.compR - sagR,
		wheelF = state.wheelAngleF,
		wheelR = state.wheelAngleR,
	}
end

local function stateFromFrame(frame: CFrame, params: RaycastParams): any
	local p = frame.Position / S
	local look = frame.LookVector
	local state = BikeDynamics.newState(spec, p.X, p.Y, p.Z, math.atan2(-look.X, -look.Z))
	local ground = BikeWorld.ground(state, params)
	BikeDynamics.stopEngine(state) -- you start it yourself
	state.rpm = 0
	local y = ground.frontY or ground.rearY
	if y then
		state.y = if ground.frontY and ground.rearY then (ground.frontY + ground.rearY) / 2 else y
		state.groundF, state.groundR = ground.frontY, ground.rearY
	end
	return state
end

-- Slide along (or crash into) whatever the sweep found.
local function collide(current: Session, before: any, hit: RaycastResult)
	local state = current.state
	local forward = Vector3.new(-math.sin(state.yaw), 0, -math.cos(state.yaw))
	local normal = (hit.Normal * Vector3.new(1, 0, 1))
	if normal.Magnitude < 1e-3 then
		return
	end
	normal = normal.Unit
	local direction = forward * math.sign(state.speed)
	local impact = math.max(0, -direction:Dot(normal)) * math.abs(state.speed)
	-- stay where we were
	state.x, state.z = before.x, before.z
	if impact > spec.crashSpeed then
		BikeDynamics.crash(state, "hit an obstacle")
		state.speed *= 0.15
		return
	end
	local along = direction - normal * direction:Dot(normal)
	if along.Magnitude > 0.35 then
		-- glancing: turn along the surface and scrub speed
		local t = along.Unit * math.sign(state.speed)
		state.yaw = math.atan2(-t.X, -t.Z)
		state.speed *= math.clamp(along.Magnitude, 0, 1) * 0.97
		state.x += (t.X * math.sign(state.speed) + normal.X) * 0.02
		state.z += (t.Z * math.sign(state.speed) + normal.Z) * 0.02
	else
		state.speed = 0
	end
end

local function stop()
	local current = session
	if not current then
		return
	end
	session = nil
	if current.connection then
		current.connection:Disconnect()
	end
	BikeInput.unbind()
	BikeFrame.applyVisual(current.chassis, { steer = 0, forkOffset = 0, swingOffset = 0, wheelF = 0, wheelR = 0 })
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
	end
	stopped:Fire()
end

local function step(dt: number)
	local current = session
	if not current or current.chassis.Parent == nil then
		return
	end
	dt = math.min(dt, 1 / 20)
	local state = current.state

	current.paramsAge += dt
	if current.paramsAge > 1 then
		current.params = BikeWorld.params(current.model)
		current.paramsAge = 0
	end

	if BikeInput.consume("toggleAutomatic") then
		state.auto = not state.auto
	end
	if BikeInput.consume("toggleAssists") then
		state.assists = not state.assists
	end
	local recover = BikeInput.consume("recover")
	local dismount = BikeInput.consume("dismount")
	local brakePressed = BikeInput.consume("brake")
	local throttle, brake, rear, steer = BikeInput.read(dt)
	current.throttle = throttle

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	if dismount and math.abs(state.speed) < 2 then
		(remotes:WaitForChild("BikeAction") :: RemoteEvent):FireServer("dismount")
	end
	if recover and (state.crashed and math.abs(state.speed) < 1 or math.abs(state.speed) < 0.5) then
		local frame = BikeFrame.upright(BikeFrame.pose(state))
		local auto, assists = state.auto, state.assists
		state = stateFromFrame(frame, current.params)
		state.auto, state.assists = auto, assists
		current.state = state
	end

	if BikeInput.consume("ignition") then
		if state.engine == "off" then
			local weights = spec.engine.starter.crankWeights
			BikeDynamics.startEngine(state, BikeDynamics.pickCranks(weights, rng:NextNumber()))
		elseif state.engine == "running" and math.abs(state.speed) < 3 then
			BikeDynamics.stopEngine(state) -- not while riding, so a stray press can't cut the engine
		end
		-- presses while the starter is turning are ignored: tapping again must not cancel the start
	end

	local ground = BikeWorld.ground(state, current.params)
	local covered = Tunnel.shelterAt(current.chassis.Position) -- the road stays dry in the tunnel
	ground.grip *= 1 - WeatherConfig.wetGripLoss * Weather.wetness() * (1 - covered)

	local previousFrame = BikeFrame.pose(state)
	local before = { x = state.x, z = state.z }
	BikeDynamics.step(state, spec, {
		throttle = throttle,
		brake = brake,
		rearBrake = rear,
		steer = steer,
		shiftUp = BikeInput.consume("shiftUp"),
		shiftDown = BikeInput.consume("shiftDown"),
		paddle = brakePressed,
		tuck = BikeInput.held("tuck"),
	}, ground, dt)

	local nextFrame = BikeFrame.pose(state)
	local hit = BikeWorld.sweep(previousFrame, nextFrame, current.params)
	if hit then
		collide(current, before, hit)
		nextFrame = BikeFrame.pose(state)
	end
	if state.y * S < -100 then
		-- fell out of the world: the server parks the bike back at its start
		current.chassis.AssemblyLinearVelocity = Vector3.zero
		current.chassis.AssemblyAngularVelocity = Vector3.zero;
		(remotes:WaitForChild("BikeAction") :: RemoteEvent):FireServer("fell")
		stop()
		return
	end

	-- Put the body at the start of this step with the velocity that carries it to the end of it, so the
	-- engine renders the new pose and replicates a smooth motion to everyone else.
	local from = BikeFrame.rootFromFrame(previousFrame)
	local to = BikeFrame.rootFromFrame(nextFrame)
	local delta = to.Rotation * from.Rotation:Inverse()
	local axis, angle = delta:ToAxisAngle()
	current.chassis.CFrame = from
	current.chassis.AssemblyLinearVelocity = (to.Position - from.Position) / dt
	current.chassis.AssemblyAngularVelocity = axis * (angle / dt)

	local visual = visualOf(state)
	BikeFrame.applyVisual(current.chassis, visual)

	current.telemetryAge += dt
	if current.telemetryAge >= 1 / Config.telemetryRate then
		current.telemetryAge = 0
		local telemetry = remotes:FindFirstChild("BikeState") :: UnreliableRemoteEvent
		telemetry:FireServer(visual.steer, visual.forkOffset, visual.swingOffset, state.speed, state.lean,
			state.rpm, state.gear, state.crashed ~= nil, state.load, state.throttle, state.limitCount,
			BikeDynamics.engineCode(state), state.crank, state.tuck)
	end
end

-- Stand the local character beside the parked bike. The server moves it too, but this client owns its
-- physics, so wait until the seat weld is gone and cancel any momentum carried over from the ride.
local function standBeside(model: Model, stand: CFrame)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (character and root and root:IsA("BasePart")) then
		return
	end
	local seat = model:FindFirstChild("RiderSeat")
	local deadline = os.clock() + 1
	while seat and seat:FindFirstChild("SeatWeld") and os.clock() < deadline do
		task.wait()
	end
	for _ = 1, 2 do
		for _, d in character:GetDescendants() do
			if d:IsA("BasePart") then
				d.AssemblyLinearVelocity = Vector3.zero
				d.AssemblyAngularVelocity = Vector3.zero
			end
		end
		character:PivotTo(stand)
		task.wait(0.15)
	end
end

local function start(model: Model, parked: CFrame)
	stop()
	local chassis = model:WaitForChild("Chassis", 5)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (chassis and chassis:IsA("BasePart") and humanoid) then
		return
	end
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	local params = BikeWorld.params(model)
	local current: Session = {
		model = model,
		chassis = chassis,
		state = stateFromFrame(BikeFrame.upright(parked), params),
		params = params,
		paramsAge = 0,
		telemetryAge = 0,
		connection = nil,
		throttle = 0,
	}
	session = current
	BikeInput.bind()
	current.connection = RunService.PreSimulation:Connect(step)
	started:Fire(current)
end

function BikeController.start()
	local action = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("BikeAction") :: RemoteEvent
	action.OnClientEvent:Connect(function(name, model, frame)
		if name == "mounted" then
			start(model, frame)
		elseif name == "dismounted" then
			stop()
			if typeof(frame) == "CFrame" then
				task.spawn(standBeside, model, frame)
			end
		end
	end)
	player.CharacterRemoving:Connect(stop)
end

return BikeController
